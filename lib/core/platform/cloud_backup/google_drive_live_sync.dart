// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../features/integrations/data/integration_settings.dart';
import '../../data/tday_store.dart';
import '../../data/tday_store_provider.dart';
import '../../data/tday_store_sync.dart';
import '../../logging/structured_file_logger.dart';
import '../cloud_endpoints.dart';
import '../oauth/authorized_client.dart';
import '../oauth/oauth_session.dart';
import 'cloud_backup_providers.dart';
import 'cloud_backup_scheduler.dart';
import 'cloud_backup_target.dart';
import 'google_drive_photo_service.dart';

/// Root Google Drive folder used across live sync, backups, media, and watch audio.
const String kTdayDriveRootFolderName = 'Tday';

/// Legacy Google Drive root folder name preserved for read-only fallback migration.
const String kTdayDriveLegacyFolderName = 'Tday Backups';

/// File name in Google Drive `"Tday"` folder used for live multi-device sync.
const String kTdayDriveLiveSyncFileName = 'tday-live-sync-v1.json';

/// Abstraction for reading and writing the shared live-sync JSON document.
abstract interface class GoogleDriveLiveSyncTarget {
  Future<Map<String, Object?>?> readLatest();
  Future<void> writeLatest(Map<String, Object?> payload);
}

/// Google Drive REST implementation of [GoogleDriveLiveSyncTarget] using `drive.file`.
class HttpGoogleDriveLiveSyncTarget implements GoogleDriveLiveSyncTarget {
  HttpGoogleDriveLiveSyncTarget({
    required http.Client client,
    required CloudEndpoints endpoints,
  }) : _client = client,
       _endpoints = endpoints;

  static const String _folderName = kTdayDriveRootFolderName;
  static const String _folderMimeType = 'application/vnd.google-apps.folder';
  static const Duration _timeout = Duration(seconds: 30);

  final http.Client _client;
  final CloudEndpoints _endpoints;
  String? _cachedFolderId;
  String? _cachedFileId;

  @override
  Future<Map<String, Object?>?> readLatest() async {
    final folderId = await _ensureFolderId();
    var fileId = await _findSyncFileId(folderId);
    if (fileId == null) {
      // Legacy fallback: check old "Tday Backups" folder if present.
      final legacyFolderId = await _findFolderByName(
        kTdayDriveLegacyFolderName,
      );
      if (legacyFolderId != null) {
        fileId = await _findSyncFileId(legacyFolderId);
      }
    }
    if (fileId == null) return null;
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files/$fileId')
        .replace(queryParameters: const <String, String>{'alt': 'media'});
    final res = await _send(() => _client.get(uri));
    if (res.statusCode == 404) {
      _cachedFileId = null;
      return null;
    }
    _throwIfError(res, '동기화 데이터를 불러오지 못했습니다.');
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map<String, Object?>) return decoded;
    if (decoded is Map) {
      return {
        for (final entry in decoded.entries)
          if (entry.key is String) entry.key as String: entry.value,
      };
    }
    return null;
  }

  @override
  Future<void> writeLatest(Map<String, Object?> payload) async {
    final folderId = await _ensureFolderId();
    final existingId = _cachedFileId ?? await _findSyncFileId(folderId);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    const boundary = 'tday_live_sync_boundary';
    final metadata = existingId == null
        ? jsonEncode(<String, Object?>{
            'name': kTdayDriveLiveSyncFileName,
            'mimeType': 'application/json',
            'parents': [folderId],
          })
        : jsonEncode(<String, Object?>{
            'name': kTdayDriveLiveSyncFileName,
            'mimeType': 'application/json',
          });
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(
        utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'),
      )
      ..add(utf8.encode('$metadata\r\n'))
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(
        utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final base = '${_endpoints.googleApisBase}/upload/drive/v3/files';
    final uri = existingId == null
        ? Uri.parse(base).replace(
            queryParameters: const <String, String>{
              'uploadType': 'multipart',
              'fields': 'id',
            },
          )
        : Uri.parse('$base/$existingId').replace(
            queryParameters: const <String, String>{
              'uploadType': 'multipart',
              'fields': 'id',
            },
          );
    final taken = body.takeBytes();
    final headers = {'Content-Type': 'multipart/related; boundary=$boundary'};
    final res = await _send(
      () => existingId == null
          ? _client.post(uri, headers: headers, body: taken)
          : _client.patch(uri, headers: headers, body: taken),
    );
    _throwIfError(res, '동기화 데이터를 저장하지 못했습니다.');
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, Object?> && decoded['id'] is String) {
      _cachedFileId = decoded['id']! as String;
    }
  }

  Future<String?> _findSyncFileId(String folderId) async {
    final cached = _cachedFileId;
    if (cached != null) return cached;
    final query =
        "name='$kTdayDriveLiveSyncFileName' and '$folderId' in parents and trashed=false";
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files')
        .replace(
          queryParameters: <String, String>{
            'q': query,
            'orderBy': 'modifiedTime desc',
            'fields': 'files(id,name)',
            'pageSize': '1',
          },
        );
    final res = await _send(() => _client.get(uri));
    _throwIfError(res, '동기화 파일을 조회하지 못했습니다.');
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, Object?>) {
      final files = decoded['files'];
      if (files is List && files.isNotEmpty) {
        final first = files.first;
        if (first is Map<String, Object?> && first['id'] is String) {
          _cachedFileId = first['id']! as String;
          return _cachedFileId;
        }
      }
    }
    return null;
  }

  Future<String?> _findFolderByName(String name) async {
    final query =
        "name='$name' and mimeType='$_folderMimeType' and trashed=false";
    final searchUri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files')
        .replace(
          queryParameters: <String, String>{
            'q': query,
            'fields': 'files(id,name)',
            'pageSize': '1',
          },
        );
    final searchRes = await _send(() => _client.get(searchUri));
    _throwIfError(searchRes, '동기화 폴더를 조회하지 못했습니다.');
    final searchJson = jsonDecode(searchRes.body);
    if (searchJson is Map<String, Object?>) {
      final files = searchJson['files'];
      if (files is List && files.isNotEmpty) {
        final first = files.first;
        if (first is Map<String, Object?> && first['id'] is String) {
          return first['id']! as String;
        }
      }
    }
    return null;
  }

  Future<String> _ensureFolderId() async {
    final cached = _cachedFolderId;
    if (cached != null) return cached;
    final found = await _findFolderByName(_folderName);
    if (found != null) {
      _cachedFolderId = found;
      return found;
    }
    final createUri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files');
    final createRes = await _send(
      () => _client.post(
        createUri,
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(<String, Object?>{
          'name': _folderName,
          'mimeType': _folderMimeType,
        }),
      ),
    );
    _throwIfError(createRes, '동기화 폴더를 생성하지 못했습니다.');
    final created = jsonDecode(createRes.body);
    if (created is Map<String, Object?> && created['id'] is String) {
      _cachedFolderId = created['id']! as String;
      return _cachedFolderId!;
    }
    throw const CloudBackupException('Google Drive 폴더 ID를 확인할 수 없습니다.');
  }

  Future<http.Response> _send(Future<http.Response> Function() fn) async {
    try {
      return await fn().timeout(_timeout);
    } on OAuthException catch (e) {
      throw CloudBackupException(
        e.message,
        needsReauth: e.needsReauth || !e.cancelled,
      );
    } on SocketException catch (e) {
      throw CloudBackupException(
        '네트워크 연결을 확인해 주세요: ${e.message}',
        isOffline: true,
      );
    } on TimeoutException {
      throw const CloudBackupException('요청 시간이 초과되었습니다.', isOffline: true);
    } on http.ClientException catch (e) {
      throw CloudBackupException(
        '네트워크 오류가 발생했습니다: ${e.message}',
        isOffline: true,
      );
    }
  }

  void _throwIfError(http.Response res, String fallbackMessage) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw CloudBackupException(
      '$fallbackMessage (HTTP ${res.statusCode})',
      statusCode: res.statusCode,
      needsReauth: res.statusCode == 401 || res.statusCode == 403,
    );
  }
}

/// Provides the Drive live-sync target, or `null` when endpoints are fake.
final googleDriveLiveSyncTargetProvider = Provider<GoogleDriveLiveSyncTarget?>((
  ref,
) {
  final endpoints = ref.watch(cloudEndpointsProvider);
  if (endpoints.isFake) return null;
  final session = ref.watch(googleOAuthSessionProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) => session.accessToken(
      scopes: OAuthScopes.googleDrive,
      forceRefresh: forceRefresh,
      interactive: false,
    ),
  );
  ref.onDispose(client.close);
  return HttpGoogleDriveLiveSyncTarget(client: client, endpoints: endpoints);
});

/// State of the Google Drive live multi-device sync controller.
class GoogleDriveLiveSyncState {
  const GoogleDriveLiveSyncState({
    this.isSyncing = false,
    this.lastSyncedAtUtc,
    this.lastError,
    this.needsReauth = false,
  });

  final bool isSyncing;
  final DateTime? lastSyncedAtUtc;
  final String? lastError;
  final bool needsReauth;

  GoogleDriveLiveSyncState copyWith({
    bool? isSyncing,
    DateTime? lastSyncedAtUtc,
    String? lastError,
    bool clearError = false,
    bool? needsReauth,
  }) {
    return GoogleDriveLiveSyncState(
      isSyncing: isSyncing ?? this.isSyncing,
      lastSyncedAtUtc: lastSyncedAtUtc ?? this.lastSyncedAtUtc,
      lastError: clearError ? null : (lastError ?? this.lastError),
      needsReauth: needsReauth ?? this.needsReauth,
    );
  }
}

/// Keeps `TdayStore` and `IntegrationSettings` synchronized across devices
/// via Google Drive whenever Google Drive integration is active.
class GoogleDriveLiveSyncController extends Notifier<GoogleDriveLiveSyncState> {
  static const Duration _resumeCooldown = Duration(minutes: 3);

  Timer? _debounce;
  Future<void>? _inFlight;
  bool _applyingRemote = false;
  DateTime? _lastAutoSyncUtc;

  TdayStore get _store => ref.read(tdayStoreProvider);

  @override
  GoogleDriveLiveSyncState build() {
    final store = ref.read(tdayStoreProvider);
    void listener() => _onStoreChanged();
    store.addListener(listener);
    final sub = ref.read(googleOAuthSessionProvider).accountChanges.listen((
      account,
    ) {
      if (account != null && state.needsReauth) {
        state = state.copyWith(needsReauth: false, clearError: true);
      }
    });
    ref.onDispose(() {
      _debounce?.cancel();
      store.removeListener(listener);
      unawaited(sub.cancel());
    });
    return const GoogleDriveLiveSyncState();
  }

  /// Background resume sync throttled by [_resumeCooldown] (3 minutes).
  Future<void> onAppResume() async {
    final now = DateTime.now().toUtc();
    if (_lastAutoSyncUtc != null &&
        now.difference(_lastAutoSyncUtc!) < _resumeCooldown) {
      return;
    }
    _lastAutoSyncUtc = now;
    await syncNow();
  }

  void _onStoreChanged() {
    if (_applyingRemote) return;
    final target = ref.read(googleDriveLiveSyncTargetProvider);
    if (target == null) return;
    final settings = ref.read(integrationSettingsProvider);
    if (!settings.googleDriveBackupEnabled) return;
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 2500),
      () => unawaited(syncNow()),
    );
  }

  /// Pulls remote Drive data, merges it into local state, and pushes the result.
  Future<void> syncNow({bool pushAfterMerge = true}) {
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _executeSync(pushAfterMerge: pushAfterMerge)
        .whenComplete(() {
          _inFlight = null;
        });
    _inFlight = future;
    return future;
  }

  Future<void> _executeSync({required bool pushAfterMerge}) async {
    if (state.needsReauth) return;
    final target = ref.read(googleDriveLiveSyncTargetProvider);
    if (target == null) return;
    final intNotifier = ref.read(integrationSettingsProvider.notifier);
    final settings = await intNotifier.ensureLoaded();
    if (!settings.googleDriveBackupEnabled) return;
    final account = await ref.read(googleOAuthSessionProvider).currentAccount();
    if (account == null ||
        !OAuthScopes.hasAllScopes(
          account.grantedScopes,
          OAuthScopes.googleDrive,
        )) {
      return;
    }

    state = state.copyWith(isSyncing: true, clearError: true);
    try {
      final remote = await target.readLatest();
      if (remote != null) {
        _applyingRemote = true;
        try {
          _store.mergeSyncPayload(remote);
          final remoteInt = TdayStoreSyncHelper.extractIntegrationSettings(
            remote,
          );
          if (remoteInt != null) {
            final changed = await intNotifier.mergeRemoteJson(remoteInt);
            if (changed) {
              final updated = ref.read(integrationSettingsProvider);
              final scheduler = ref.read(cloudBackupSchedulerProvider.notifier);
              await scheduler.setTargetEnabled(
                CloudBackupTargetId.googleDrive,
                updated.googleDriveBackupEnabled,
                syncSettings: false,
              );
              await scheduler.setTargetEnabled(
                CloudBackupTargetId.oneDrive,
                updated.oneDriveBackupEnabled,
                syncSettings: false,
              );
            }
          }
        } finally {
          _applyingRemote = false;
        }
      }
      if (pushAfterMerge) {
        await _uploadPendingActivityPhotos();
        final latestSettings = ref.read(integrationSettingsProvider);
        final payload = _store.buildSyncPayload(
          integrationSettings: latestSettings.toJson(),
        );
        await target.writeLatest(payload);
      }
      await _downloadMissingRemotePhotos();
      _lastAutoSyncUtc = DateTime.now().toUtc();
      state = state.copyWith(
        isSyncing: false,
        lastSyncedAtUtc: _lastAutoSyncUtc,
        needsReauth: false,
      );
    } on CloudBackupException catch (e) {
      state = state.copyWith(
        isSyncing: false,
        lastError: e.message,
        needsReauth: e.needsReauth,
      );
    } catch (e) {
      state = state.copyWith(isSyncing: false, lastError: '동기화 오류: $e');
    }
  }

  /// Uploads any local activity photos not yet mapped in `photoCloudIds` to
  /// `Google Drive > Tday/media/`, ignoring per-file errors so sync continues.
  Future<void> _uploadPendingActivityPhotos() async {
    final photoService = ref.read(googleDrivePhotoServiceProvider);
    if (photoService == null) return;
    final snapshot = _store.activities
        .where((a) => !a.isDeleted && a.photoPaths.isNotEmpty)
        .toList();
    for (final block in snapshot) {
      var updatedMap = Map<String, String>.from(block.photoCloudIds);
      var changed = false;
      for (final path in block.photoPaths) {
        if (updatedMap.containsKey(path)) continue;
        final file = File(path);
        if (!file.existsSync()) continue;
        try {
          final driveId = await photoService.uploadMediaToTdayFolder(path);
          final fileName = path.split(RegExp(r'[/\\]')).last;
          updatedMap[path] = driveId;
          updatedMap[fileName] = driveId;
          changed = true;
        } catch (e, st) {
          TdayLog.warning(
            'GoogleDriveLiveSyncController._uploadPendingActivityPhotos',
            'Failed uploading photo $path: $e',
          );
          assert(() {
            // ignore: avoid_print
            print('photo upload failed: $e\n$st');
            return true;
          }());
        }
      }
      if (changed) {
        _applyingRemote = true;
        try {
          _store.upsertActivity(
            block.copyWith(
              photoCloudIds: updatedMap,
              updatedAtUtc: DateTime.now().toUtc(),
            ),
          );
        } finally {
          _applyingRemote = false;
        }
      }
    }
  }

  /// Pre-downloads any remote `photoCloudIds` missing from local disk/cache into
  /// persistent `<ApplicationSupportDirectory>/media_cache/`.
  Future<void> _downloadMissingRemotePhotos() async {
    final photoService = ref.read(googleDrivePhotoServiceProvider);
    if (photoService == null) return;
    final snapshot = _store.activities
        .where((a) => !a.isDeleted && a.photoCloudIds.isNotEmpty)
        .toList();
    for (final block in snapshot) {
      for (final path in block.photoPaths) {
        if (File(path).existsSync()) continue;
        final fileName = path.split(RegExp(r'[/\\]')).last;
        final driveId =
            block.photoCloudIds[path] ?? block.photoCloudIds[fileName];
        if (driveId == null || driveId.isEmpty) continue;
        final cached = await GoogleDrivePhotoService.findExistingCachedPath(
          driveId,
          fileName,
        );
        if (cached != null) continue;
        try {
          await photoService.downloadDriveFileById(driveId, fileName);
        } catch (e) {
          TdayLog.warning(
            'GoogleDriveLiveSyncController._downloadMissingRemotePhotos',
            'Failed downloading photo $fileName ($driveId): $e',
          );
        }
      }
    }
  }
}

final googleDriveLiveSyncProvider =
    NotifierProvider<GoogleDriveLiveSyncController, GoogleDriveLiveSyncState>(
      GoogleDriveLiveSyncController.new,
    );
