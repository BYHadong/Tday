import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/services/telemetry_session_coalescer.dart';

void main() {
  final baseUtc = DateTime.utc(2026, 12, 29, 1, 0);

  DeviceActivitySession makeSession({
    DevicePlatform platform = DevicePlatform.windows,
    ActivitySessionKind kind = ActivitySessionKind.windowFocus,
    String appId = 'Code.exe',
    String appLabel = 'Visual Studio Code',
    String? detailTitle = 'main.dart - Tday',
    int startSec = 0,
    int endSec = 600,
  }) {
    final start = baseUtc.add(Duration(seconds: startSec));
    final end = baseUtc.add(Duration(seconds: endSec));
    return DeviceActivitySession(
      id: DeviceActivitySession.buildDeterministicId(
        devicePlatform: platform,
        kind: kind,
        appId: appId,
        startedAtUtc: start,
      ),
      devicePlatform: platform,
      kind: kind,
      appId: appId,
      appLabel: appLabel,
      detailTitle: detailTitle,
      startedAtUtc: start,
      endedAtUtc: end,
      updatedAtUtc: end,
    );
  }

  group('TelemetrySessionCoalescer', () {
    test(
      'drops transient glances shorter than 20s but preserves powerState',
      () {
        final results = TelemetrySessionCoalescer.coalesce([
          makeSession(appId: 'explorer.exe', startSec: 0, endSec: 12),
          makeSession(appId: 'Code.exe', startSec: 20, endSec: 39), // 19s
          makeSession(
            appId: 'chrome.exe',
            startSec: 40,
            endSec: 60,
          ), // 20s kept
          makeSession(
            kind: ActivitySessionKind.powerState,
            appId: 'windows.system.power',
            appLabel: 'Windows 시스템',
            detailTitle: 'PC 켜짐',
            startSec: 0,
            endSec: 0,
          ),
        ]);

        expect(results.length, 2);
        expect(
          results.any((s) => s.kind == ActivitySessionKind.powerState),
          isTrue,
        );
        expect(results.any((s) => s.appId == 'chrome.exe'), isTrue);
        expect(results.any((s) => s.appId == 'explorer.exe'), isFalse);
        expect(results.any((s) => s.appId == 'Code.exe'), isFalse);
      },
    );

    test(
      'merges consecutive same-app sessions within 2m gap and splits > 2m',
      () {
        final results = TelemetrySessionCoalescer.coalesce([
          makeSession(startSec: 0, endSec: 300, detailTitle: 'timeline.dart'),
          makeSession(startSec: 420, endSec: 900, detailTitle: 'timeline.dart'),
          makeSession(
            startSec: 1021,
            endSec: 1500,
            detailTitle: 'settings.dart',
          ),
        ]);

        expect(results.length, 2);
        expect(results[0].startedAtUtc, baseUtc);
        expect(
          results[0].endedAtUtc,
          baseUtc.add(const Duration(seconds: 900)),
        );
        expect(results[0].detailTitle, 'timeline.dart');
        expect(
          results[1].startedAtUtc,
          baseUtc.add(const Duration(seconds: 1021)),
        );
      },
    );

    test('redacts password managers, banking apps, incognito, and PII/tokens', () {
      final pw = TelemetrySessionCoalescer.sanitizeSession(
        makeSession(
          appId: 'Bitwarden.exe',
          appLabel: 'Bitwarden',
          detailTitle: 'Google Master Password',
        ),
      );
      expect(pw.detailTitle, isNull);

      final bank = TelemetrySessionCoalescer.sanitizeSession(
        makeSession(
          platform: DevicePlatform.android,
          kind: ActivitySessionKind.appUsage,
          appId: 'com.shinhan.sbanking',
          appLabel: '신한은행',
          detailTitle: '계좌 110-123-456789 이체',
        ),
      );
      expect(bank.detailTitle, isNull);

      final incognito = TelemetrySessionCoalescer.sanitizeSession(
        makeSession(
          appId: 'msedge.exe',
          appLabel: 'Microsoft Edge',
          detailTitle: 'Some Page - InPrivate',
        ),
      );
      expect(incognito.detailTitle, isNull);

      final secretMode = TelemetrySessionCoalescer.sanitizeSession(
        makeSession(
          appId: 'chrome.exe',
          appLabel: 'Chrome',
          detailTitle: '시크릿 모드 탭',
        ),
      );
      expect(secretMode.detailTitle, isNull);

      final scrubbed = TelemetrySessionCoalescer.sanitizeTitle(
        appId: 'chrome.exe',
        appLabel: 'Chrome',
        rawTitle:
            'Docs https://example.com?token=abc123 Bearer eyJhbGciOiJIUzI1NiJ9 '
            'card 4111-1111-1111-1111 rrn 990101-1234567 acct 110-222-333444',
      );
      expect(scrubbed, isNotNull);
      expect(scrubbed, isNot(contains('token=')));
      expect(scrubbed, isNot(contains('Bearer')));
      expect(scrubbed, isNot(contains('4111')));
      expect(scrubbed, isNot(contains('990101-1234567')));
      expect(scrubbed, isNot(contains('110-222-333444')));
      expect(scrubbed, contains('Docs'));
    });

    test('buildCompactDigestForDate caps daily digest to maxSessions', () {
      final dayLocal = DateTime(2026, 12, 29);
      final dayUtc = dayLocal.toUtc();
      final many = [
        for (var i = 0; i < 60; i++)
          DeviceActivitySession(
            id: 's_$i',
            devicePlatform: DevicePlatform.windows,
            kind: ActivitySessionKind.windowFocus,
            appId: 'app_$i.exe',
            appLabel: 'App $i',
            startedAtUtc: dayUtc.add(Duration(minutes: i * 10)),
            endedAtUtc: dayUtc.add(Duration(minutes: i * 10 + 5)),
            updatedAtUtc: dayUtc.add(Duration(minutes: i * 10 + 5)),
          ),
      ];

      final digest = TelemetrySessionCoalescer.buildCompactDigestForDate(
        many,
        dayLocal,
        maxSessions: 20,
      );
      expect(digest.length, 20);
      for (var i = 1; i < digest.length; i++) {
        expect(
          digest[i].startedAtUtc.isBefore(digest[i - 1].startedAtUtc),
          isFalse,
        );
      }
    });
  });
}
