import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_backup/google_drive_backup_target.dart';
import 'package:tday/core/platform/cloud_backup/google_drive_live_sync.dart';
import 'package:tday/core/platform/cloud_endpoints.dart';

void main() {
  test('Google Drive root folder constants are unified to Tday', () {
    expect(kTdayDriveRootFolderName, 'Tday');
    expect(kTdayDriveLegacyFolderName, 'Tday Backups');
    expect(GoogleDriveBackupTarget.folderName, 'Tday');
    expect(GoogleDriveBackupTarget.backupsSubfolderName, 'backups');
  });

  test(
    'ActivityBlock photoCloudIds round-trips JSON and unions during sync merge',
    () {
      final t1 = DateTime.utc(2026, 12, 25, 1, 0);
      final t2 = DateTime.utc(2026, 12, 25, 1, 5);
      final localBlock = ActivityBlock(
        id: 'act_photo',
        title: '면허 발급',
        startUtc: t1,
        endUtc: t2,
        categoryId: 'cat_work',
        photoPaths: const ['a.jpg'],
        photoCloudIds: const {'a.jpg': 'drive_id_a'},
        updatedAtUtc: t1,
      );

      final roundTrip = ActivityBlock.fromJson(localBlock.toJson());
      expect(roundTrip.photoCloudIds, {'a.jpg': 'drive_id_a'});

      final store = TdayStore(clock: () => t2, seed: false);
      store.upsertActivity(localBlock);

      final incoming = localBlock.copyWith(
        photoPaths: const ['a.jpg', 'b.jpg'],
        photoCloudIds: const {'b.jpg': 'drive_id_b'},
        updatedAtUtc: t2,
      );
      store.mergeSyncPayload({
        'activities': [incoming.toJson()],
      });

      final merged = store.activities.singleWhere((a) => a.id == 'act_photo');
      expect(merged.photoCloudIds, {
        'a.jpg': 'drive_id_a',
        'b.jpg': 'drive_id_b',
      });
    },
  );

  test('AppSettings targetActiveMinutes defaults to 480 and round-trips', () {
    const defaults = AppSettings();
    expect(defaults.targetActiveMinutes, 480);
    final custom = defaults.copyWith(targetActiveMinutes: 360);
    expect(AppSettings.fromJson(custom.toJson()).targetActiveMinutes, 360);
  });

  test('HttpGoogleDriveLiveSyncTarget.readLatest falls back to legacy Tday Backups folder', () async {
    final mockClient = MockClient((req) async {
      final q = req.url.queryParameters['q'] ?? '';
      if (req.method == 'GET' && q.contains("name='Tday'")) {
        return http.Response(jsonEncode({'files': []}), 200);
      }
      if (req.method == 'POST' && req.url.path.endsWith('/drive/v3/files')) {
        return http.Response(jsonEncode({'id': 'new_tday_folder'}), 200);
      }
      if (req.method == 'GET' && q.contains("'new_tday_folder' in parents")) {
        return http.Response(jsonEncode({'files': []}), 200);
      }
      if (req.method == 'GET' && q.contains("name='Tday Backups'")) {
        return http.Response(
          jsonEncode({
            'files': [
              {'id': 'legacy_folder', 'name': 'Tday Backups'},
            ],
          }),
          200,
        );
      }
      if (req.method == 'GET' && q.contains("'legacy_folder' in parents")) {
        return http.Response(
          jsonEncode({
            'files': [
              {'id': 'legacy_sync_file', 'name': kTdayDriveLiveSyncFileName},
            ],
          }),
          200,
        );
      }
      if (req.method == 'GET' &&
          req.url.path.endsWith('/drive/v3/files/legacy_sync_file')) {
        return http.Response(
          jsonEncode({'schemaVersion': 1, 'fromLegacy': true}),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final target = HttpGoogleDriveLiveSyncTarget(
      client: mockClient,
      endpoints: const CloudEndpoints.production(),
    );
    final payload = await target.readLatest();
    expect(payload, isNotNull);
    expect(payload!['fromLegacy'], isTrue);
  });
}
