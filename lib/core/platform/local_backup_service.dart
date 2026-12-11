import 'dart:convert';

import 'local_backup_service_web.dart'
    if (dart.library.io) 'local_backup_service_io.dart'
    as impl;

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

/// Local encrypted/structured snapshot backup & 3-step restore service.
abstract interface class LocalBackupService {
  /// Exports a snapshot to [backupDirPath] and prunes older snapshots beyond
  /// [retainCount].
  Future<BackupSnapshotMeta> exportSnapshot({
    required String backupDirPath,
    required Map<String, Object?> data,
    int retainCount = 7,
    bool encryptedEnvelope = true,
  });

  /// Step 1: Lists available snapshots in [backupDirPath], newest first.
  Future<List<BackupSnapshotMeta>> listSnapshots(String backupDirPath);

  /// Step 2: Reads and validates a snapshot for user preview before restore.
  Future<BackupRestorePreview> previewSnapshot(String snapshotPath);

  /// Step 3: Applies/returns the validated snapshot payload for DB restore.
  Future<Map<String, Object?>> restoreSnapshot(String snapshotPath);

  /// Builds a serialized JSON string suitable for Web download export.
  String buildWebDownloadPayload({
    required Map<String, Object?> data,
    DateTime Function()? nowUtc,
  });
}

/// Shared pure-Dart helper for serializing a structured backup envelope.
String encodeBackupEnvelope({
  required Map<String, Object?> data,
  required bool encryptedEnvelope,
  DateTime Function()? nowUtc,
}) {
  final clock = nowUtc ?? () => DateTime.now().toUtc();
  final timestamp = clock().toUtc();
  final recordCount = data.length;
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
