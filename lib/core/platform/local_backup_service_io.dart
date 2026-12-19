import 'dart:io';

import 'package:flutter/services.dart';

import 'app_profile.dart';
import 'local_backup_service.dart';

LocalBackupService createLocalBackupServiceImpl({
  DateTime Function()? nowUtc,
}) => IoLocalBackupService(nowUtc: nowUtc);

/// `dart:io`-backed [LocalBackupService] for Android and Desktop.
class IoLocalBackupService implements LocalBackupService {
  IoLocalBackupService({DateTime Function()? nowUtc})
    : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final DateTime Function() _nowUtc;
  static const MethodChannel _storageChannel = MethodChannel(
    'com.byhadong.tday/storage',
  );

  @override
  Future<String> defaultBackupDirectory() async {
    if (Platform.isAndroid) {
      try {
        final dir = await _storageChannel.invokeMethod<String>(
          'getBackupDirectory',
        );
        if (dir != null && dir.isNotEmpty) return dir;
      } on MissingPluginException {
        // Fallback when running outside Android host.
      }
      return '/data/user/0/com.byhadong.tday/files/backups';
    }
    final prof = sanitizeProfileName(tdayProfileEnv);
    if (Platform.isWindows) {
      if (prof.isNotEmpty) {
        final appData =
            Platform.environment['APPDATA'] ??
            Platform.environment['USERPROFILE'] ??
            '.';
        return '$appData\\Tday\\profiles\\$prof\\backups';
      }
      final profile = Platform.environment['USERPROFILE'] ?? '.';
      return '$profile\\Documents\\TdayBackups';
    }
    final home = Platform.environment['HOME'] ?? '.';
    if (prof.isNotEmpty) {
      return '$home/.local/share/tday/profiles/$prof/backups';
    }
    return '$home/TdayBackups';
  }

  @override
  Future<BackupSnapshotMeta> exportSnapshot({
    required String backupDirPath,
    required Map<String, Object?> data,
    required String passphrase,
    int retainCount = 7,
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
    final file = File('${dir.path}${Platform.pathSeparator}$id.tdayenc');
    final encrypted = encodeEncryptedBackupBytes(
      data: data,
      passphrase: passphrase,
      nowUtc: () => now,
    );
    await file.writeAsBytes(encrypted, flush: true);
    await _pruneOldSnapshots(dir, retainCount);

    final preview = decodeEncryptedBackupBytes(
      bytes: encrypted,
      snapshotId: id,
      passphrase: passphrase,
    );

    return BackupSnapshotMeta(
      id: id,
      filePath: file.path,
      createdAtUtc: now,
      recordCount: preview.recordCount,
      isEncryptedEnvelope: true,
    );
  }

  @override
  Future<List<BackupSnapshotMeta>> listSnapshots(
    String backupDirPath, {
    String? passphrase,
  }) async {
    final dir = Directory(backupDirPath);
    if (!await dir.exists()) return const [];
    final files = await dir
        .list()
        .where(
          (entity) =>
              entity is File &&
              entity.path.endsWith('.tdayenc') &&
              entity.uri.pathSegments.last.startsWith('tday_backup_'),
        )
        .cast<File>()
        .toList();

    files.sort((a, b) => b.path.compareTo(a.path));
    final metas = <BackupSnapshotMeta>[];
    for (final file in files) {
      final id = file.uri.pathSegments.last.replaceAll('.tdayenc', '');
      var createdAt =
          _parseTimestampFromId(id) ?? (await file.stat()).modified.toUtc();
      var recordCount = 0;
      if (passphrase != null && passphrase.isNotEmpty) {
        try {
          final preview = await previewSnapshot(
            file.path,
            passphrase: passphrase,
          );
          createdAt = preview.createdAtUtc;
          recordCount = preview.recordCount;
        } on LocalBackupException {
          // Keep metadata entry even if passphrase differs for this snapshot.
        }
      }
      metas.add(
        BackupSnapshotMeta(
          id: id,
          filePath: file.path,
          createdAtUtc: createdAt,
          recordCount: recordCount,
          isEncryptedEnvelope: true,
        ),
      );
    }
    return metas;
  }

  DateTime? _parseTimestampFromId(String id) {
    const prefix = 'tday_backup_';
    if (!id.startsWith(prefix)) return null;
    final ms = int.tryParse(id.substring(prefix.length));
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  @override
  Future<BackupRestorePreview> previewSnapshot(
    String snapshotPath, {
    required String passphrase,
  }) async {
    final file = File(snapshotPath);
    if (!await file.exists()) {
      throw LocalBackupException('Snapshot not found: $snapshotPath');
    }
    final bytes = await file.readAsBytes();
    final id = file.uri.pathSegments.last.replaceAll('.tdayenc', '');
    return decodeEncryptedBackupBytes(
      bytes: bytes,
      snapshotId: id,
      passphrase: passphrase,
    );
  }

  @override
  Future<Map<String, Object?>> restoreSnapshot(
    String snapshotPath, {
    required String passphrase,
  }) async {
    final preview = await previewSnapshot(snapshotPath, passphrase: passphrase);
    return preview.payload;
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
  Future<int> deleteAllSnapshots(String backupDirPath) async {
    final dir = Directory(backupDirPath);
    if (!await dir.exists()) return 0;
    var deleted = 0;
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.tdayenc')) {
        await entity.delete();
        deleted++;
      }
    }
    return deleted;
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
              entity.path.endsWith('.tdayenc') &&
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
