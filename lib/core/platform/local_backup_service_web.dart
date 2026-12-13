import 'dart:typed_data';

import 'local_backup_service.dart';

LocalBackupService createLocalBackupServiceImpl({
  DateTime Function()? nowUtc,
}) =>
    WebLocalBackupService(nowUtc: nowUtc);

/// Web-safe stub for [LocalBackupService].
class WebLocalBackupService implements LocalBackupService {
  WebLocalBackupService({DateTime Function()? nowUtc})
      : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final DateTime Function() _nowUtc;

  @override
  Future<String> defaultBackupDirectory() async => 'web://downloads';

  @override
  Future<BackupSnapshotMeta> exportSnapshot({
    required String backupDirPath,
    required Map<String, Object?> data,
    required String passphrase,
    int retainCount = 7,
  }) async {
    throw const LocalBackupException(
      'File-system backup export is not supported on Web; use buildWebDownloadPayload.',
    );
  }

  @override
  Future<List<BackupSnapshotMeta>> listSnapshots(
    String backupDirPath, {
    String? passphrase,
  }) async {
    return const [];
  }

  @override
  Future<BackupRestorePreview> previewSnapshot(
    String snapshotPath, {
    required String passphrase,
  }) async {
    throw const LocalBackupException(
      'File-system backup preview is not supported on Web.',
    );
  }

  @override
  Future<Map<String, Object?>> restoreSnapshot(
    String snapshotPath, {
    required String passphrase,
  }) async {
    throw const LocalBackupException(
      'File-system backup restore is not supported on Web.',
    );
  }

  @override
  Future<BackupRestorePreview> importSnapshotBytes(
    Uint8List bytes, {
    String snapshotId = 'imported_snapshot',
    required String passphrase,
  }) async {
    return decodeEncryptedBackupBytes(
      bytes: bytes,
      snapshotId: snapshotId,
      passphrase: passphrase,
    );
  }

  @override
  Future<int> deleteAllSnapshots(String backupDirPath) async => 0;

  @override
  String buildWebDownloadPayload({
    required Map<String, Object?> data,
    DateTime Function()? nowUtc,
  }) {
    return encodeBackupEnvelope(
      data: data,
      encryptedEnvelope: false,
      nowUtc: nowUtc ?? _nowUtc,
    );
  }
}
