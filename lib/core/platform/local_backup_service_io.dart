import 'dart:convert';
import 'dart:io';

import 'local_backup_service.dart';

LocalBackupService createLocalBackupServiceImpl({
  DateTime Function()? nowUtc,
}) => IoLocalBackupService(nowUtc: nowUtc);

/// `dart:io`-backed [LocalBackupService] for Android and Desktop.
class IoLocalBackupService implements LocalBackupService {
  IoLocalBackupService({DateTime Function()? nowUtc})
    : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final DateTime Function() _nowUtc;

  @override
  Future<BackupSnapshotMeta> exportSnapshot({
    required String backupDirPath,
    required Map<String, Object?> data,
    int retainCount = 7,
    bool encryptedEnvelope = true,
  }) async {
    if (retainCount < 1) {
      throw const LocalBackupException('retainCount must be at least 1');
    }
    final dir = Directory(backupDirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final now = _nowUtc().toUtc();
    final id = 'tday_backup_${now.millisecondsSinceEpoch}';
    final file = File('${dir.path}${Platform.pathSeparator}$id.json');
    final encoded = encodeBackupEnvelope(
      data: data,
      encryptedEnvelope: encryptedEnvelope,
      nowUtc: () => now,
    );
    await file.writeAsString(encoded, flush: true);
    await _pruneOldSnapshots(dir, retainCount);

    return BackupSnapshotMeta(
      id: id,
      filePath: file.path,
      createdAtUtc: now,
      recordCount: data.length,
      isEncryptedEnvelope: encryptedEnvelope,
    );
  }

  @override
  Future<List<BackupSnapshotMeta>> listSnapshots(String backupDirPath) async {
    final dir = Directory(backupDirPath);
    if (!await dir.exists()) return const [];
    final files = await dir
        .list()
        .where(
          (entity) =>
              entity is File &&
              entity.path.endsWith('.json') &&
              entity.uri.pathSegments.last.startsWith('tday_backup_'),
        )
        .cast<File>()
        .toList();

    files.sort((a, b) => b.path.compareTo(a.path));
    final metas = <BackupSnapshotMeta>[];
    for (final file in files) {
      final preview = await previewSnapshot(file.path);
      metas.add(
        BackupSnapshotMeta(
          id: preview.snapshotId,
          filePath: file.path,
          createdAtUtc: preview.createdAtUtc,
          recordCount: preview.recordCount,
          isEncryptedEnvelope: true,
        ),
      );
    }
    return metas;
  }

  @override
  Future<BackupRestorePreview> previewSnapshot(String snapshotPath) async {
    final file = File(snapshotPath);
    if (!await file.exists()) {
      throw LocalBackupException('Snapshot not found: $snapshotPath');
    }
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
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
      snapshotId: file.uri.pathSegments.last.replaceAll('.json', ''),
      createdAtUtc:
          createdAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      recordCount: recordCount is int ? recordCount : payload.length,
      schemaVersion: schemaVersion is int ? schemaVersion : 1,
      payload: payload,
    );
  }

  @override
  Future<Map<String, Object?>> restoreSnapshot(String snapshotPath) async {
    final preview = await previewSnapshot(snapshotPath);
    return preview.payload;
  }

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

  Future<void> _pruneOldSnapshots(Directory dir, int retainCount) async {
    final files = await dir
        .list()
        .where(
          (entity) =>
              entity is File &&
              entity.path.endsWith('.json') &&
              entity.uri.pathSegments.last.startsWith('tday_backup_'),
        )
        .cast<File>()
        .toList();
    if (files.length <= retainCount) return;
    files.sort((a, b) => b.path.compareTo(a.path));
    for (var i = retainCount; i < files.length; i++) {
      await files[i].delete();
    }
  }
}
