import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';

void main() {
  test(
    'deviceActivitySessions round-trips JSON, prunes old, and sync merges',
    () {
      final now = DateTime.utc(2026, 12, 29, 10, 0);
      final mobileStore = TdayStore(seed: false, clock: () => now);
      final pcStore = TdayStore(seed: false, clock: () => now);

      final recentStart = now.subtract(const Duration(hours: 2));
      final recentSession = DeviceActivitySession(
        id: DeviceActivitySession.buildDeterministicId(
          devicePlatform: DevicePlatform.android,
          kind: ActivitySessionKind.mediaPlayback,
          appId: 'com.google.android.youtube',
          startedAtUtc: recentStart,
        ),
        devicePlatform: DevicePlatform.android,
        kind: ActivitySessionKind.mediaPlayback,
        appId: 'com.google.android.youtube',
        appLabel: 'YouTube',
        detailTitle: 'Flutter Devlog',
        startedAtUtc: recentStart,
        endedAtUtc: recentStart.add(const Duration(minutes: 25)),
        updatedAtUtc: now,
      );

      final oldSession = DeviceActivitySession(
        id: 'tel_old',
        devicePlatform: DevicePlatform.android,
        kind: ActivitySessionKind.appUsage,
        appId: 'com.kakao.talk',
        appLabel: '카카오톡',
        startedAtUtc: now.subtract(const Duration(days: 45)),
        endedAtUtc: now.subtract(const Duration(days: 45, minutes: -10)),
        updatedAtUtc: now.subtract(const Duration(days: 45)),
      );

      mobileStore.upsertDeviceActivitySessions([recentSession, oldSession]);
      expect(mobileStore.deviceActivitySessions.length, 2);

      // JSON persistence round-trip
      final serialized = mobileStore.toJson();
      final hydrated = TdayStore(seed: false, clock: () => now);
      hydrated.loadFromJson(serialized);
      expect(hydrated.deviceActivitySessions.length, 2);

      // Prune older than 30 days
      final pruned = mobileStore.pruneOldDeviceActivitySessions(retainDays: 30);
      expect(pruned, 1);
      expect(mobileStore.deviceActivitySessions.length, 1);

      // LAN / Drive sync merge mobile -> PC
      final payload = mobileStore.buildSyncPayload();
      final firstMerge = pcStore.mergeSyncPayload(payload);
      expect(firstMerge.acceptedCount, greaterThanOrEqualTo(1));
      expect(pcStore.deviceActivitySessions.length, 1);
      expect(pcStore.deviceActivitySessions.first.appLabel, 'YouTube');
      expect(
        pcStore.deviceActivitySessions.first.detailTitle,
        'Flutter Devlog',
      );

      // Idempotent second merge (deviceActivitySessions does not duplicate or re-accept)
      final secondSessionMerge =
          TdayStoreSyncHelper.mergeDeviceActivitySessions(
            local: List.of(pcStore.deviceActivitySessions),
            raw: payload['deviceActivitySessions'],
          );
      expect(secondSessionMerge, 0);
      pcStore.mergeSyncPayload(payload);
      expect(pcStore.deviceActivitySessions.length, 1);
    },
  );
}
