// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../cloud_endpoints.dart';
import '../google/google_calendar_service.dart';
import '../oauth/oauth_session.dart';
import 'cloud_backup_target.dart';
import 'google_drive_live_sync.dart';

/// Google Drive implementation of [CloudBackupTarget] using `drive.file` scope.
class GoogleDriveBackupTarget implements CloudBackupTarget {
  GoogleDriveBackupTarget({
    required http.Client client,
    required CloudEndpoints endpoints,
  }) : _client = client,
       _endpoints = endpoints;

  static const String folderName = kTdayDriveRootFolderName;
  static const String backupsSubfolderName = 'backups';
  static const String _folderMimeType = 'application/vnd.google-apps.folder';
  static const int _multipartLimitBytes = 5 * 1024 * 1024;
  static const Duration _timeout = Duration(seconds: 30);

  final http.Client _client;
  final CloudEndpoints _endpoints;
  String? _cachedFolderId;

  @override
  String get targetId => 'google_drive';

  @override
  String get displayName => 'Google Drive';

  @override
  Future<CloudBackupSnapshot> upload(String name, Uint8List bytes) async {
    final folderId = await _ensureFolderId();
    if (bytes.length <= _multipartLimitBytes) {
      return _uploadMultipart(name: name, bytes: bytes, folderId: folderId);
    }
    return _uploadResumable(name: name, bytes: bytes, folderId: folderId);
  }

  @override
  Future<List<CloudBackupSnapshot>> list() async {
    final folderId = await _ensureFolderId();
    final snapshots = await _listSnapshotsInFolder(folderId);
    if (snapshots.isEmpty) {
      final legacyId = await _findNamedFolder(kTdayDriveLegacyFolderName);
      if (legacyId != null) {
        snapshots.addAll(await _listSnapshotsInFolder(legacyId));
      }
    }
    snapshots.sort((a, b) => b.createdAtUtc.compareTo(a.createdAtUtc));
    return snapshots;
  }

  Future<List<CloudBackupSnapshot>> _listSnapshotsInFolder(
    String folderId,
  ) async {
    final query = "'$folderId' in parents and trashed=false";
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files')
        .replace(
          queryParameters: <String, String>{
            'q': query,
            'orderBy': 'createdTime desc',
            'fields': 'files(id,name,size,createdTime)',
            'pageSize': '100',
          },
        );
    final res = await _send(() => _client.get(uri));
    _throwIfError(res, '백업 목록을 불러오지 못했습니다.');
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, Object?>) return <CloudBackupSnapshot>[];
    final files = decoded['files'];
    if (files is! List) return <CloudBackupSnapshot>[];
    final snapshots = <CloudBackupSnapshot>[];
    for (final item in files) {
      if (item is Map<String, Object?>) {
        final snap = _parseSnapshot(item);
        if (snap != null && snap.name != kTdayDriveLiveSyncFileName) {
          snapshots.add(snap);
        }
      }
    }
    return snapshots;
  }

  @override
  Future<Uint8List> download(String id) async {
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files/$id')
        .replace(queryParameters: const <String, String>{'alt': 'media'});
    final res = await _send(() => _client.get(uri));
    _throwIfError(res, '백업 파일을 다운로드하지 못했습니다.');
    return res.bodyBytes;
  }

  @override
  Future<void> delete(String id) async {
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files/$id');
    final res = await _send(() => _client.delete(uri));
    if (res.statusCode == 404) return;
    _throwIfError(res, '백업 파일을 삭제하지 못했습니다.');
  }

  Future<String> _ensureFolderId() async {
    final cached = _cachedFolderId;
    if (cached != null) return cached;

    final rootId = await _ensureNamedFolder(folderName);
    final backupsId = await _ensureNamedFolder(
      backupsSubfolderName,
      parentId: rootId,
    );
    _cachedFolderId = backupsId;
    return backupsId;
  }

  Future<String?> _findNamedFolder(String name, {String? parentId}) async {
    final qParts = <String>[
      "name='$name'",
      "mimeType='$_folderMimeType'",
      'trashed=false',
      if (parentId != null) "'$parentId' in parents",
    ];
    final searchUri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files')
        .replace(
          queryParameters: <String, String>{
            'q': qParts.join(' and '),
            'fields': 'files(id,name)',
            'pageSize': '1',
          },
        );
    final searchRes = await _send(() => _client.get(searchUri));
    _throwIfError(searchRes, '백업 폴더를 조회하지 못했습니다.');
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

  Future<String> _ensureNamedFolder(String name, {String? parentId}) async {
    final found = await _findNamedFolder(name, parentId: parentId);
    if (found != null) return found;

    final createUri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files');
    final createRes = await _send(
      () => _client.post(
        createUri,
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(<String, Object?>{
          'name': name,
          'mimeType': _folderMimeType,
          if (parentId != null) 'parents': [parentId],
        }),
      ),
    );
    _throwIfError(createRes, '백업 폴더를 생성하지 못했습니다.');
    final created = jsonDecode(createRes.body);
    if (created is Map<String, Object?> && created['id'] is String) {
      return created['id']! as String;
    }
    throw const CloudBackupException('Google Drive 폴더 ID를 확인할 수 없습니다.');
  }

  Future<CloudBackupSnapshot> _uploadMultipart({
    required String name,
    required Uint8List bytes,
    required String folderId,
  }) async {
    const boundary = 'tday_drive_multipart_boundary';
    final metadataJson = jsonEncode(<String, Object?>{
      'name': name,
      'parents': [folderId],
    });
    final builder = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(
        utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'),
      )
      ..add(utf8.encode('$metadataJson\r\n'))
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/octet-stream\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final uri = Uri.parse('${_endpoints.googleApisBase}/upload/drive/v3/files')
        .replace(
          queryParameters: const <String, String>{
            'uploadType': 'multipart',
            'fields': 'id,name,size,createdTime',
          },
        );
    final res = await _send(
      () => _client.post(
        uri,
        headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
        body: builder.takeBytes(),
      ),
    );
    _throwIfError(res, 'Google Drive 업로드에 실패했습니다.');
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, Object?>) {
      final snap = _parseSnapshot(decoded, fallbackSize: bytes.length);
      if (snap != null) return snap;
    }
    throw const CloudBackupException('업로드 응답을 해석할 수 없습니다.');
  }

  Future<CloudBackupSnapshot> _uploadResumable({
    required String name,
    required Uint8List bytes,
    required String folderId,
  }) async {
    final initUri =
        Uri.parse('${_endpoints.googleApisBase}/upload/drive/v3/files').replace(
          queryParameters: const <String, String>{
            'uploadType': 'resumable',
            'fields': 'id,name,size,createdTime',
          },
        );
    final initRes = await _send(
      () => _client.post(
        initUri,
        headers: {
          'Content-Type': 'application/json; charset=UTF-8',
          'X-Upload-Content-Type': 'application/octet-stream',
          'X-Upload-Content-Length': '${bytes.length}',
        },
        body: jsonEncode(<String, Object?>{
          'name': name,
          'parents': [folderId],
        }),
      ),
    );
    _throwIfError(initRes, 'Google Drive resumable 업로드를 시작하지 못했습니다.');
    final location = initRes.headers['location'];
    if (location == null || location.isEmpty) {
      throw const CloudBackupException('업로드 세션 URL을 받지 못했습니다.');
    }
    final putRes = await _send(
      () => _client.put(
        Uri.parse(location),
        headers: {
          'Content-Type': 'application/octet-stream',
          'Content-Length': '${bytes.length}',
        },
        body: bytes,
      ),
    );
    _throwIfError(putRes, 'Google Drive resumable 업로드에 실패했습니다.');
    final decoded = jsonDecode(putRes.body);
    if (decoded is Map<String, Object?>) {
      final snap = _parseSnapshot(decoded, fallbackSize: bytes.length);
      if (snap != null) return snap;
    }
    throw const CloudBackupException('업로드 응답을 해석할 수 없습니다.');
  }

  CloudBackupSnapshot? _parseSnapshot(
    Map<String, Object?> json, {
    int? fallbackSize,
  }) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String) return null;
    final rawSize = json['size'];
    final sizeBytes = switch (rawSize) {
      int v => v,
      String s => int.tryParse(s) ?? (fallbackSize ?? 0),
      _ => fallbackSize ?? 0,
    };
    final createdRaw = json['createdTime'];
    final createdAt = createdRaw is String
        ? DateTime.tryParse(createdRaw)?.toUtc()
        : null;
    return CloudBackupSnapshot(
      id: id,
      name: name,
      sizeBytes: sizeBytes,
      createdAtUtc: createdAt ?? DateTime.now().toUtc(),
      targetId: targetId,
    );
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
      throw const CloudBackupException(
        '요청 시간이 초과되었습니다. 잠시 후 다시 시도해 주세요.',
        isOffline: true,
      );
    } on http.ClientException catch (e) {
      throw CloudBackupException(
        '네트워크 오류가 발생했습니다: ${e.message}',
        isOffline: true,
      );
    }
  }

  void _throwIfError(http.Response res, String fallbackMessage) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    if (res.statusCode == 401 || res.statusCode == 403) {
      final parsed = GoogleApiException.fromResponse(res, 'Google Drive 백업 실패');
      if (parsed.isApiDisabled) {
        throw CloudBackupException(
          parsed.message,
          statusCode: res.statusCode,
          needsReauth: false,
        );
      }
      if (parsed.isScopeInsufficient) {
        throw CloudBackupException(
          parsed.message,
          statusCode: res.statusCode,
          needsReauth: true,
        );
      }
      throw CloudBackupException(
        'Google Drive 인증이 만료되었습니다. 다시 연결해 주세요.',
        statusCode: res.statusCode,
        needsReauth: true,
      );
    }
    throw CloudBackupException(
      '$fallbackMessage (HTTP ${res.statusCode})',
      statusCode: res.statusCode,
    );
  }
}
