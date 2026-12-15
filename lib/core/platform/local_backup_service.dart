import 'dart:convert';
import 'dart:typed_data';

import 'local_backup_service_web.dart'
    if (dart.library.io) 'local_backup_service_io.dart'
    as impl;
import 'tday_crypto.dart';

/// Metadata for a single local backup snapshot file.
class BackupSnapshotMeta {
  const BackupSnapshotMeta({
    required this.id,
    required this.filePath,
    required this.createdAtUtc,
    required this.recordCount,
    required this.isEncryptedEnvelope,
  });

  final String id;
  final String filePath;
  final DateTime createdAtUtc;
  final int recordCount;
  final bool isEncryptedEnvelope;
}

/// Step-2 preview before applying a backup restore.
class BackupRestorePreview {
  const BackupRestorePreview({
    required this.snapshotId,
    required this.createdAtUtc,
    required this.recordCount,
    required this.schemaVersion,
    required this.payload,
  });

  final String snapshotId;
  final DateTime createdAtUtc;
  final int recordCount;
  final int schemaVersion;
  final Map<String, Object?> payload;
}

class LocalBackupException implements Exception {
  const LocalBackupException(this.message);
  final String message;

  @override
  String toString() => 'LocalBackupException: $message';
}

/// Local AES-256-GCM encrypted snapshot backup & 3-step restore service.
abstract interface class LocalBackupService {
  /// Returns the platform-appropriate default backup directory.
  Future<String> defaultBackupDirectory();

  /// Exports an AES-256-GCM encrypted `.tdayenc` snapshot to [backupDirPath]
  /// and prunes older snapshots beyond [retainCount].
  Future<BackupSnapshotMeta> exportSnapshot({
    required String backupDirPath,
    required Map<String, Object?> data,
    required String passphrase,
    int retainCount = 7,
  });

  /// Step 1: Lists available `.tdayenc` snapshots in [backupDirPath], newest first.
  Future<List<BackupSnapshotMeta>> listSnapshots(
    String backupDirPath, {
    String? passphrase,
  });

  /// Step 2: Decrypts and validates a `.tdayenc` snapshot for user preview.
  Future<BackupRestorePreview> previewSnapshot(
    String snapshotPath, {
    required String passphrase,
  });

  /// Step 3: Decrypts and returns the validated snapshot payload for DB restore.
  Future<Map<String, Object?>> restoreSnapshot(
    String snapshotPath, {
    required String passphrase,
  });

  /// Decrypts raw `.tdayenc` bytes (e.g. from file picker or web upload).
  Future<BackupRestorePreview> importSnapshotBytes(
    Uint8List bytes, {
    String snapshotId = 'imported_snapshot',
    required String passphrase,
  });

  /// Deletes all `.tdayenc` backup snapshots in [backupDirPath] and returns the count deleted.
  Future<int> deleteAllSnapshots(String backupDirPath);

  /// Builds a serialized JSON string suitable for Web download export.
  String buildWebDownloadPayload({
    required Map<String, Object?> data,
    DateTime Function()? nowUtc,
  });
}

/// Shared pure-Dart helper for serializing & encrypting a `.tdayenc` snapshot.
Uint8List encodeEncryptedBackupBytes({
  required Map<String, Object?> data,
  required String passphrase,
  DateTime Function()? nowUtc,
}) {
  final jsonStr = encodeBackupEnvelope(
    data: data,
    encryptedEnvelope: true,
    nowUtc: nowUtc,
  );
  return TdayCrypto.encryptBytes(
    plaintext: Uint8List.fromList(utf8.encode(jsonStr)),
    passphrase: passphrase,
  );
}

/// Shared pure-Dart helper for decrypting & parsing a `.tdayenc` snapshot.
BackupRestorePreview decodeEncryptedBackupBytes({
  required Uint8List bytes,
  required String snapshotId,
  required String passphrase,
}) {
  final Uint8List plainBytes;
  try {
    plainBytes = TdayCrypto.decryptBytes(
      ciphertext: bytes,
      passphrase: passphrase,
    );
  } on FormatException catch (e) {
    throw LocalBackupException('Failed to decrypt backup: ${e.message}');
  }

  final decoded = jsonDecode(utf8.decode(plainBytes));
  if (decoded is! Map<String, Object?>) {
    throw const LocalBackupException('Invalid backup snapshot format');
  }
  final payload = decoded['payload'];
  if (payload is! Map<String, Object?>) {
    throw const LocalBackupException('Missing backup payload');
  }
  final createdAtRaw = decoded['createdAtUtc'];
  final createdAt = createdAtRaw is String
      ? DateTime.tryParse(createdAtRaw)?.toUtc()
      : null;
  final schemaVersion = decoded['schemaVersion'];
  final recordCount = decoded['recordCount'];

  return BackupRestorePreview(
    snapshotId: snapshotId,
    createdAtUtc:
        createdAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    recordCount: recordCount is int ? recordCount : _countRecords(payload),
    schemaVersion: schemaVersion is int ? schemaVersion : 1,
    payload: payload,
  );
}

int _countRecords(Map<String, Object?> payload) {
  var total = 0;
  for (final value in payload.values) {
    if (value is List) {
      total += value.length;
    } else {
      total += 1;
    }
  }
  return total;
}

/// Shared pure-Dart helper for serializing a structured backup envelope.
String encodeBackupEnvelope({
  required Map<String, Object?> data,
  required bool encryptedEnvelope,
  DateTime Function()? nowUtc,
}) {
  final clock = nowUtc ?? () => DateTime.now().toUtc();
  final timestamp = clock().toUtc();
  final recordCount = _countRecords(data);
  final envelope = <String, Object?>{
    'schemaVersion': 1,
    'createdAtUtc': timestamp.toIso8601String(),
    'encryptedEnvelope': encryptedEnvelope,
    'recordCount': recordCount,
    'payload': data,
  };
  return jsonEncode(envelope);
}

LocalBackupService createLocalBackupService({DateTime Function()? nowUtc}) =>
    impl.createLocalBackupServiceImpl(nowUtc: nowUtc);
