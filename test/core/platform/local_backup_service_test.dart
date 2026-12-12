import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  group('LocalBackupService', () {
    test('exports encrypted .tdayenc snapshots, prunes to retainCount, and restores',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('tday_backup_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      var tick = 0;
      final service = createLocalBackupService(
        nowUtc: () => DateTime.utc(2026, 12, 12, 0, 0, ++tick),
      );

      await service.exportSnapshot(
        backupDirPath: tempDir.path,
        data: {'v': 1},
        retainCount: 2,
      );
      await service.exportSnapshot(
        backupDirPath: tempDir.path,
        data: {'v': 2},
        retainCount: 2,
      );
      final meta3 = await service.exportSnapshot(
        backupDirPath: tempDir.path,
        data: {'v': 3},
        retainCount: 2,
      );

      expect(meta3.filePath.endsWith('.tdayenc'), isTrue);
      expect(meta3.isEncryptedEnvelope, isTrue);

      final snapshots = await service.listSnapshots(tempDir.path);
      expect(snapshots, hasLength(2));

      final preview = await service.previewSnapshot(snapshots.first.filePath);
      expect(preview.payload['v'], 3);

      final restored = await service.restoreSnapshot(snapshots.first.filePath);
      expect(restored['v'], 3);

      final bytes = await File(snapshots.first.filePath).readAsBytes();
      final imported = await service.importSnapshotBytes(bytes);
      expect(imported.payload['v'], 3);

      expect(
        () => service.previewSnapshot(
          snapshots.first.filePath,
          passphrase: 'wrong-passphrase',
        ),
        throwsA(isA<LocalBackupException>()),
      );
    });

    test('defaultBackupDirectory returns platform-aware path', () async {
      final service = createLocalBackupService();
      final dir = await service.defaultBackupDirectory();
      expect(dir, isNotEmpty);
      expect(dir.startsWith('D:\\TdayBackups'), isFalse);
    });

    test('builds web download payload string', () {
      final service = createLocalBackupService();
      final payload = service.buildWebDownloadPayload(
        data: {'items': 42},
        nowUtc: () => DateTime.utc(2026, 12, 12),
      );
      expect(payload, contains('"items":42'));
      expect(payload, contains('"schemaVersion":1'));
    });
  });
}
