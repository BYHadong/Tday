import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/data/tday_store_provider.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_providers.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_scheduler.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_target.dart';
import 'package:tday/core/platform/secret_store.dart';

class _InMemoryCloudTarget implements CloudBackupTarget {
  _InMemoryCloudTarget(this.targetId, this.displayName);

  @override
  final String targetId;
  @override
  final String displayName;

  final List<(CloudBackupSnapshot, Uint8List)> items = [];
  bool shouldFail = false;
  int _seq = 1;

  @override
  Future<CloudBackupSnapshot> upload(String name, Uint8List bytes) async {
    if (shouldFail) {
      throw const CloudBackupException('Upload failed', statusCode: 500);
    }
    final snap = CloudBackupSnapshot(
      id: 'snap_${_seq++}',
      name: name,
      sizeBytes: bytes.length,
      createdAtUtc: DateTime.utc(2026, 12, 20, 5, _seq),
      targetId: targetId,
    );
    items.insert(0, (snap, bytes));
    return snap;
  }

  @override
  Future<List<CloudBackupSnapshot>> list() async =>
      items.map((e) => e.$1).toList();

  @override
  Future<Uint8List> download(String id) async =>
      items.firstWhere((e) => e.$1.id == id).$2;

  @override
  Future<void> delete(String id) async {
    items.removeWhere((e) => e.$1.id == id);
  }
}

void main() {
  test(
    'CloudBackupScheduler encrypts, uploads, prunes retention, and restores',
    () async {
      final store = TdayStore();
      final secrets = InMemorySecretStore();
      final driveTarget = _InMemoryCloudTarget('google_drive', 'Google Drive');
      final oneDriveTarget = _InMemoryCloudTarget('onedrive', 'OneDrive');
      var now = DateTime.utc(2026, 12, 20, 5, 0);

      final container = ProviderContainer(
        overrides: [
          tdayStoreSourceProvider.overrideWithValue(store),
          secretStoreProvider.overrideWithValue(secrets),
          googleDriveBackupTargetProvider.overrideWithValue(driveTarget),
          oneDriveBackupTargetProvider.overrideWithValue(oneDriveTarget),
          cloudBackupClockProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);

      final scheduler = container.read(cloudBackupSchedulerProvider.notifier);
      await scheduler.setPassphrase('strong-passphrase');
      await scheduler.setTargetEnabled(CloudBackupTargetId.googleDrive, true);
      await scheduler.setRetentionCount(2);

      // Run 3 backups; retention=2 should prune the oldest.
      await scheduler.runNow();
      now = now.add(const Duration(minutes: 1));
      await scheduler.runNow();
      now = now.add(const Duration(minutes: 1));
      await scheduler.runNow();

      expect(driveTarget.items, hasLength(2));
      expect(
        container
            .read(cloudBackupSchedulerProvider)
            .statusOf(CloudBackupTargetId.googleDrive)
            .lastSuccessUtc,
        now,
      );

      // Download & preview
      final latestId = driveTarget.items.first.$1.id;
      final preview = await scheduler.downloadAndPreview(
        targetId: CloudBackupTargetId.googleDrive,
        snapshotId: latestId,
        passphrase: 'strong-passphrase',
      );
      expect(preview.snapshotId, latestId);
    },
  );

  test('CloudBackupScheduler records backoff on failure', () async {
    final store = TdayStore();
    final secrets = InMemorySecretStore();
    final driveTarget = _InMemoryCloudTarget('google_drive', 'Google Drive')
      ..shouldFail = true;
    final oneDriveTarget = _InMemoryCloudTarget('onedrive', 'OneDrive');
    final now = DateTime.utc(2026, 12, 20, 5, 0);

    final container = ProviderContainer(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(store),
        secretStoreProvider.overrideWithValue(secrets),
        googleDriveBackupTargetProvider.overrideWithValue(driveTarget),
        oneDriveBackupTargetProvider.overrideWithValue(oneDriveTarget),
        cloudBackupClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);

    final scheduler = container.read(cloudBackupSchedulerProvider.notifier);
    await scheduler.setPassphrase('strong-passphrase');
    await scheduler.setTargetEnabled(CloudBackupTargetId.googleDrive, true);
    await scheduler.runNow();

    final status = container
        .read(cloudBackupSchedulerProvider)
        .statusOf(CloudBackupTargetId.googleDrive);
    expect(status.consecutiveFailures, 1);
    expect(status.lastError, contains('Upload failed'));
    expect(status.nextRetryAfterUtc, now.add(const Duration(minutes: 1)));
  });
}
