import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  group('LocalBackupService', () {
    test('exports encrypted .tdayenc snapshots, prunes to retainCount, and restores', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tday_backup_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      var tick = 0;
      const passphrase = 'test-backup-passphrase';
      final service = createLocalBackupService(
        nowUtc: () => DateTime.utc(2026, 12, 12, 0, 0, ++tick),
      );

      await service.exportSnapshot(
        backupDirPath: tempDir.path,
        data: {'v': 1},
        passphrase: passphrase,
        retainCount: 2,
      );
      await service.exportSnapshot(
        backupDirPath: tempDir.path,
        data: {'v': 2},
        passphrase: passphrase,
        retainCount: 2,
      );
      final meta3 = await service.exportSnapshot(
        backupDirPath: tempDir.path,
        data: {'v': 3},
        passphrase: passphrase,
        retainCount: 2,
      );

      expect(meta3.filePath.endsWith('.tdayenc'), isTrue);
      expect(meta3.isEncryptedEnvelope, isTrue);

      final snapshotsNoPass = await service.listSnapshots(tempDir.path);
      expect(snapshotsNoPass, hasLength(2));
      expect(snapshotsNoPass.first.recordCount, 0);

      final snapshots = await service.listSnapshots(
        tempDir.path,
        passphrase: passphrase,
      );
      expect(snapshots, hasLength(2));
      expect(snapshots.first.recordCount, 1);

      final preview = await service.previewSnapshot(
        snapshots.first.filePath,
        passphrase: passphrase,
      );
      expect(preview.payload['v'], 3);

      final restored = await service.restoreSnapshot(
        snapshots.first.filePath,
        passphrase: passphrase,
      );
      expect(restored['v'], 3);

      final bytes = await File(snapshots.first.filePath).readAsBytes();
      final imported = await service.importSnapshotBytes(
        bytes,
        passphrase: passphrase,
      );
      expect(imported.payload['v'], 3);

      expect(
        () => service.previewSnapshot(
          snapshots.first.filePath,
          passphrase: 'wrong-passphrase',
        ),
        throwsA(isA<LocalBackupException>()),
      );

      final deletedCount = await service.deleteAllSnapshots(tempDir.path);
      expect(deletedCount, 2);
      expect(await service.listSnapshots(tempDir.path), isEmpty);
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
