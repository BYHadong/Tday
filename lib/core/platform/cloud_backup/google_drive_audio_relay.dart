// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io' show HttpException;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../domain/voice_models.dart';
import '../cloud_endpoints.dart';
import '../tday_crypto.dart';

/// Descriptor of an encrypted audio file sitting in Google Drive `audio_inbox/`.
class DriveAudioInboxEntry {
  const DriveAudioInboxEntry({
    required this.fileId,
    required this.fileName,
    required this.chunkId,
  });

  final String fileId;
  final String fileName;
  final String chunkId;
}

/// Transport abstraction for Opt-in Google Drive `Tday/audio_inbox/` E2EE relay.
abstract interface class GoogleDriveAudioRelayTarget {
  Future<List<DriveAudioInboxEntry>> listInbox();
  Future<void> uploadEncrypted(String chunkId, Uint8List encryptedBytes);
  Future<Uint8List?> downloadEncrypted(String fileId);
  Future<void> deleteInboxFile(String fileId);
}

/// Google Drive REST implementation using `drive.file` (`Tday/audio_inbox/`).
class HttpGoogleDriveAudioRelayTarget implements GoogleDriveAudioRelayTarget {
  HttpGoogleDriveAudioRelayTarget({
    required http.Client client,
    required CloudEndpoints endpoints,
  }) : _client = client,
       _endpoints = endpoints;

  static const String _rootFolder = 'Tday';
  static const String _legacyRootFolder = 'Tday Backups';
  static const String _inboxFolder = 'audio_inbox';
  static const String _folderMime = 'application/vnd.google-apps.folder';

  final http.Client _client;
  final CloudEndpoints _endpoints;
  String? _inboxFolderId;

  Future<String?> _findFolder(String name, {String? parentId}) async {
    final qParts = <String>[
      "name = '$name'",
      "mimeType = '$_folderMime'",
      'trashed = false',
      if (parentId != null) "'$parentId' in parents",
    ];
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files')
        .replace(
          queryParameters: {'q': qParts.join(' and '), 'fields': 'files(id)'},
        );
    final res = await _client.get(uri);
    if (res.statusCode == 200) {
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      final files = (body as Map)['files'] as List?;
      if (files != null && files.isNotEmpty) {
        return (files.first as Map)['id'] as String;
      }
    }
    return null;
  }

  Future<String> _ensureFolder(String name, {String? parentId}) async {
    final found = await _findFolder(name, parentId: parentId);
    if (found != null) return found;
    final createRes = await _client.post(
      Uri.parse('${_endpoints.googleApisBase}/drive/v3/files'),
      headers: const {'Content-Type': 'application/json; charset=UTF-8'},
      body: jsonEncode({
        'name': name,
        'mimeType': _folderMime,
        if (parentId != null) 'parents': [parentId],
      }),
    );
    final created = jsonDecode(utf8.decode(createRes.bodyBytes)) as Map;
    return created['id'] as String;
  }

  Future<String> _ensureInboxFolderId() async {
    final cached = _inboxFolderId;
    if (cached != null) return cached;
    final rootId = await _ensureFolder(_rootFolder);
    final inboxId = await _ensureFolder(_inboxFolder, parentId: rootId);
    _inboxFolderId = inboxId;
    return inboxId;
  }

  @override
  Future<List<DriveAudioInboxEntry>> listInbox() async {
    final inboxId = await _ensureInboxFolderId();
    final entries = await _listInboxEntries(inboxId);
    if (entries.isNotEmpty) return entries;
    // Read-only fallback to legacy Tday Backups/audio_inbox without creating it.
    final legacyRootId = await _findFolder(_legacyRootFolder);
    if (legacyRootId == null) return entries;
    final legacyInboxId = await _findFolder(
      _inboxFolder,
      parentId: legacyRootId,
    );
    if (legacyInboxId == null) return entries;
    return _listInboxEntries(legacyInboxId);
  }

  Future<List<DriveAudioInboxEntry>> _listInboxEntries(String inboxId) async {
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files')
        .replace(
          queryParameters: {
            'q': "'$inboxId' in parents and trashed = false",
            'fields': 'files(id,name)',
          },
        );
    final res = await _client.get(uri);
    if (res.statusCode < 200 || res.statusCode >= 300) return const [];
    final files =
        ((jsonDecode(utf8.decode(res.bodyBytes)) as Map)['files'] as List?) ??
        const [];
    return files
        .whereType<Map>()
        .map((f) {
          final name = f['name'] as String? ?? '';
          final chunkId = name.endsWith('.opus.enc')
              ? name.substring(0, name.length - '.opus.enc'.length)
              : name;
          return DriveAudioInboxEntry(
            fileId: f['id'] as String? ?? '',
            fileName: name,
            chunkId: chunkId,
          );
        })
        .where((e) => e.fileId.isNotEmpty && e.chunkId.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<void> uploadEncrypted(String chunkId, Uint8List encryptedBytes) async {
    final inboxId = await _ensureInboxFolderId();
    final fileName = '$chunkId.opus.enc';
    const boundary = 'tday_audio_relay_boundary';
    final meta = jsonEncode({
      'name': fileName,
      'mimeType': 'application/octet-stream',
      'parents': [inboxId],
    });
    final body = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n',
        ),
      )
      ..add(
        utf8.encode(
          '--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n',
        ),
      )
      ..add(encryptedBytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final res = await _client.post(
      Uri.parse(
        '${_endpoints.googleApisBase}/upload/drive/v3/files?uploadType=multipart',
      ),
      headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
      body: body.takeBytes(),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('Drive audio upload failed: HTTP ${res.statusCode}');
    }
  }

  @override
  Future<Uint8List?> downloadEncrypted(String fileId) async {
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files/$fileId')
        .replace(queryParameters: const {'alt': 'media'});
    final res = await _client.get(uri);
    if (res.statusCode == 404) return null;
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        'Drive audio download failed: HTTP ${res.statusCode}',
      );
    }
    return res.bodyBytes;
  }

  @override
  Future<void> deleteInboxFile(String fileId) async {
    final uri = Uri.parse(
      '${_endpoints.googleApisBase}/drive/v3/files/$fileId',
    );
    await _client.delete(uri);
  }
}

/// Opt-in E2EE Google Drive `audio_inbox/` relay coordinator.
///
/// Enforces Priority 1: Drive `audio_inbox/` files are deleted ONLY AFTER
/// `transcribedAtUtc != null && integrityVerified`.
class GoogleDriveAudioRelay {
  GoogleDriveAudioRelay({required GoogleDriveAudioRelayTarget target})
    : _target = target;

  final GoogleDriveAudioRelayTarget _target;

  /// Encrypts [rawAudioBytes] client-side with [TdayCrypto] and uploads to `audio_inbox/`.
  Future<void> pushEncryptedChunk({
    required String chunkId,
    required Uint8List rawAudioBytes,
    required String relayPassphrase,
  }) async {
    final sealed = TdayCrypto.encryptBytes(
      plaintext: rawAudioBytes,
      passphrase: relayPassphrase,
      iterations: 1000,
    );
    await _target.uploadEncrypted(chunkId, sealed);
  }

  /// Pulls, decrypts, verifies SHA-256, and delegates processing via [onChunkReady].
  /// Deletes Drive `audio_inbox/` file ONLY when [onChunkReady] confirms
  /// `chunk.transcribedAtUtc != null && integrityVerified`.
  Future<int> pullAndProcess({
    required String relayPassphrase,
    required Future<({VoiceCaptureChunk? chunk, bool integrityVerified})>
    Function(String chunkId, Uint8List rawAudioBytes, String audioSha256)
    onChunkReady,
  }) async {
    final entries = await _target.listInbox();
    var processed = 0;
    for (final entry in entries) {
      final sealed = await _target.downloadEncrypted(entry.fileId);
      if (sealed == null) continue;
      final raw = TdayCrypto.decryptBytes(
        ciphertext: sealed,
        passphrase: relayPassphrase,
        iterations: 1000,
      );
      final audioSha = sha256.convert(raw).toString();
      final outcome = await onChunkReady(entry.chunkId, raw, audioSha);
      final transcribed = outcome.chunk?.transcribedAtUtc != null;
      if (transcribed && outcome.integrityVerified) {
        await _target.deleteInboxFile(entry.fileId);
        processed++;
      }
    }
    return processed;
  }
}
