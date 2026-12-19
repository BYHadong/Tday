// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../cloud_endpoints.dart';
import '../oauth/oauth_session.dart';
import 'cloud_backup_target.dart';

/// OneDrive implementation of [CloudBackupTarget] using Graph app folder.
class OneDriveBackupTarget implements CloudBackupTarget {
  OneDriveBackupTarget({
    required http.Client client,
    required CloudEndpoints endpoints,
  }) : _client = client,
       _endpoints = endpoints;

  static const int _simplePutLimitBytes = 4 * 1024 * 1024;
  static const Duration _timeout = Duration(seconds: 30);

  final http.Client _client;
  final CloudEndpoints _endpoints;

  @override
  String get targetId => 'onedrive';

  @override
  String get displayName => 'OneDrive';

  @override
  Future<CloudBackupSnapshot> upload(String name, Uint8List bytes) async {
    if (bytes.length <= _simplePutLimitBytes) {
      return _uploadSimple(name: name, bytes: bytes);
    }
    return _uploadSession(name: name, bytes: bytes);
  }

  @override
  Future<List<CloudBackupSnapshot>> list() async {
    final uri =
        Uri.parse('${_endpoints.msGraphBase}/me/drive/special/approot/children')
            .replace(
              queryParameters: const <String, String>{
                r'$orderby': 'createdDateTime desc',
                r'$select': 'id,name,size,createdDateTime',
              },
            );
    final res = await _send(() => _client.get(uri));
    _throwIfError(res, 'OneDrive 백업 목록을 불러오지 못했습니다.');
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, Object?>) return const [];
    final items = decoded['value'];
    if (items is! List) return const [];
    final snapshots = <CloudBackupSnapshot>[];
    for (final item in items) {
      if (item is Map<String, Object?>) {
        final snap = _parseSnapshot(item);
        if (snap != null) snapshots.add(snap);
      }
    }
    snapshots.sort((a, b) => b.createdAtUtc.compareTo(a.createdAtUtc));
    return snapshots;
  }

  @override
  Future<Uint8List> download(String id) async {
    final uri = Uri.parse(
      '${_endpoints.msGraphBase}/me/drive/items/$id/content',
    );
    final res = await _send(() => _client.get(uri));
    _throwIfError(res, 'OneDrive 백업 파일을 다운로드하지 못했습니다.');
    return res.bodyBytes;
  }

  @override
  Future<void> delete(String id) async {
    final uri = Uri.parse('${_endpoints.msGraphBase}/me/drive/items/$id');
    final res = await _send(() => _client.delete(uri));
    if (res.statusCode == 404) return;
    _throwIfError(res, 'OneDrive 백업 파일을 삭제하지 못했습니다.');
  }

  Future<CloudBackupSnapshot> _uploadSimple({
    required String name,
    required Uint8List bytes,
  }) async {
    final encodedName = Uri.encodeComponent(name);
    final uri = Uri.parse(
      '${_endpoints.msGraphBase}/me/drive/special/approot:/$encodedName:/content',
    );
    final res = await _send(
      () => _client.put(
        uri,
        headers: const {'Content-Type': 'application/octet-stream'},
        body: bytes,
      ),
    );
    _throwIfError(res, 'OneDrive 업로드에 실패했습니다.');
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, Object?>) {
      final snap = _parseSnapshot(decoded, fallbackSize: bytes.length);
      if (snap != null) return snap;
    }
    throw const CloudBackupException('OneDrive 업로드 응답을 해석할 수 없습니다.');
  }

  Future<CloudBackupSnapshot> _uploadSession({
    required String name,
    required Uint8List bytes,
  }) async {
    final encodedName = Uri.encodeComponent(name);
    final sessionUri = Uri.parse(
      '${_endpoints.msGraphBase}/me/drive/special/approot:/$encodedName:/createUploadSession',
    );
    final sessionRes = await _send(
      () => _client.post(
        sessionUri,
        headers: const {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(const <String, Object?>{
          'item': <String, Object?>{
            '@microsoft.graph.conflictBehavior': 'replace',
          },
        }),
      ),
    );
    _throwIfError(sessionRes, 'OneDrive 업로드 세션을 시작하지 못했습니다.');
    final sessionJson = jsonDecode(sessionRes.body);
    final uploadUrl = sessionJson is Map<String, Object?>
        ? sessionJson['uploadUrl'] as String?
        : null;
    if (uploadUrl == null || uploadUrl.isEmpty) {
      throw const CloudBackupException('OneDrive 업로드 URL을 받지 못했습니다.');
    }
    final putRes = await _send(
      () => _client.put(
        Uri.parse(uploadUrl),
        headers: {
          'Content-Type': 'application/octet-stream',
          'Content-Length': '${bytes.length}',
          'Content-Range': 'bytes 0-${bytes.length - 1}/${bytes.length}',
        },
        body: bytes,
      ),
    );
    _throwIfError(putRes, 'OneDrive 세션 업로드에 실패했습니다.');
    final decoded = jsonDecode(putRes.body);
    if (decoded is Map<String, Object?>) {
      final snap = _parseSnapshot(decoded, fallbackSize: bytes.length);
      if (snap != null) return snap;
    }
    throw const CloudBackupException('OneDrive 업로드 응답을 해석할 수 없습니다.');
  }

  CloudBackupSnapshot? _parseSnapshot(
    Map<String, Object?> json, {
    int? fallbackSize,
  }) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String) return null;
    final rawSize = json['size'];
    final sizeBytes = rawSize is int ? rawSize : (fallbackSize ?? 0);
    final createdRaw = json['createdDateTime'];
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
      throw CloudBackupException(
        'OneDrive 인증이 만료되었습니다. 다시 연결해 주세요.',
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
