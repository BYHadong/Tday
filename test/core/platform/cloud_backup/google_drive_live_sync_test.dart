import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_backup/google_drive_backup_target.dart';
import 'package:tday/core/platform/cloud_backup/google_drive_live_sync.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/integrations/data/integration_settings.dart';

import '../../../helpers/fake_oauth_session.dart';

class _FakeLiveSyncTarget implements GoogleDriveLiveSyncTarget {
  Map<String, Object?>? latest;
  int writeCount = 0;

  @override
  Future<Map<String, Object?>?> readLatest() async => latest;

  @override
  Future<void> writeLatest(Map<String, Object?> payload) async {
    writeCount++;
    latest = payload;
  }
}

void main() {
  test('GoogleDriveLiveSyncController pulls remote, merges store + settings, and pushes merged JSON', () async {
    final remoteStore = TdayStore(seed: false);
    remoteStore.upsertPayment(
      PaymentLog(
        id: 'pay_remote',
        timestampUtc: DateTime.utc(2026, 12, 23, 3),
        amount: 15000,
        merchant: '드라이브 지출',
        categoryId: 'cat_food',
        updatedAtUtc: DateTime.utc(2026, 12, 23, 3),
      ),
    );
    remoteStore.upsertKnownGoogleCalendar(
      const GoogleCalendarInfo(
        id: 'cal_drive@group.calendar.google.com',
        summary: '가족',
      ),
    );
    final remoteSettings = IntegrationSettings(
      googleDriveBackupEnabled: true,
      googleCalendarEnabled: true,
      updatedAtUtc: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );

    final fakeTarget = _FakeLiveSyncTarget()
      ..latest = remoteStore.buildSyncPayload(
        integrationSettings: remoteSettings.toJson(),
      );

    final localStore = TdayStore(seed: false);
    localStore.upsertTodo(
      const TodoSchedule(id: 'todo_local', title: '로컬 할일', type: TodoType.todo),
    );

    final google = FakeOAuthSession(
      provider: OAuthProviderId.google,
      initialAccount: OAuthAccount(
        provider: OAuthProviderId.google,
        email: 'user@example.com',
        displayName: 'User',
        grantedScopes: OAuthScopes.googleDrive,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(localStore),
        googleOAuthSessionProvider.overrideWithValue(google),
        googleDriveLiveSyncTargetProvider.overrideWithValue(fakeTarget),
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(integrationSettingsProvider.notifier)
        .setGoogleDriveBackupEnabled(true);

    await container.read(googleDriveLiveSyncProvider.notifier).syncNow();

    expect(localStore.payments.any((p) => p.id == 'pay_remote'), isTrue);
    expect(
      localStore.knownGoogleCalendars
          .firstWhere((c) => c.id == 'cal_drive@group.calendar.google.com')
          .summary,
      '가족',
    );
    expect(
      container.read(integrationSettingsProvider).googleCalendarEnabled,
      isTrue,
    );
    expect(fakeTarget.writeCount, 1);
    final pushedTodos = fakeTarget.latest?['todos'] as List<Object?>?;
    expect(pushedTodos?.any((t) => (t as Map)['id'] == 'todo_local'), isTrue);
    expect(
      container.read(googleDriveLiveSyncProvider).lastSyncedAtUtc,
      isNotNull,
    );
    expect(container.read(googleDriveLiveSyncProvider).lastError, isNull);
  });

  test(
    'HttpGoogleDriveBackupTarget.list excludes kTdayDriveLiveSyncFileName',
    () async {
      final mockClient = MockClient((request) async {
        final q = request.url.queryParameters['q'] ?? '';
        if (q.contains("name = 'Tday Backups'")) {
          return http.Response(
            jsonEncode({
              'files': [
                {'id': 'folder_1'},
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'files': [
              {
                'id': 'f_sync',
                'name': kTdayDriveLiveSyncFileName,
                'modifiedTime': '2026-12-23T05:00:00Z',
                'size': '1024',
              },
              {
                'id': 'f_bak',
                'name': 'tday-backup-2026-12-23T05-00-00.000Z.tdayenc',
                'modifiedTime': '2026-12-23T05:00:00Z',
                'size': '2048',
              },
            ],
          }),
          200,
        );
      });

      final target = GoogleDriveBackupTarget(
        client: mockClient,
        endpoints: CloudEndpoints.production(),
      );
      final entries = await target.list();
      expect(entries.length, 1);
      expect(entries.single.id, 'f_bak');
      expect(entries.any((e) => e.name == kTdayDriveLiveSyncFileName), isFalse);
    },
  );
}
