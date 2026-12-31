import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/system_models.dart';
import 'package:tday/core/platform/collector_platform_bridge.dart';
import 'package:tday/core/platform/pc_collector_bridge.dart';
import 'package:tday/features/pairing/data/lan_providers.dart';
import 'package:tday/features/settings/presentation/mobile_permissions_card.dart';
import 'package:tday/features/settings/presentation/pc_telemetry_settings_card.dart';
import 'package:tday/features/timeline/data/timeline_ai_generator.dart';
import 'package:tday/theme/tday_theme.dart';

void main() {
  group('Round 5 Exhaustive QA — Adversarial Matrix', () {
    testWidgets(
      'PcTelemetrySettingsCard survives desktop widths, Light/Dark, and destructive .exe fuzzing',
      (tester) async {
        final store = TdayStore(seed: false);
        final fakePcBridge = SimulatedPcCollectorBridge();

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          for (final size in const [
            Size(1440, 900),
            Size(1280, 800),
            Size(960, 840),
          ]) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  tdayStoreSourceProvider.overrideWithValue(store),
                  pcCollectorBridgeProvider.overrideWithValue(fakePcBridge),
                ],
                child: MaterialApp(
                  theme: TdayTheme.light,
                  darkTheme: TdayTheme.dark,
                  themeMode: mode,
                  home: const Scaffold(
                    body: SingleChildScrollView(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: PcTelemetrySettingsCard(),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text('PC 활동·전원 기록'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        }

        // Destructive fuzzing on excluded .exe input
        final input = find.byKey(const ValueKey('pc_exclude_exe_input'));
        final addBtn = find.byKey(const ValueKey('pc_exclude_exe_add_btn'));

        // Empty / whitespace rejected
        await tester.enterText(input, '   ');
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expect(store.appSettings.pcExcludedExecutables, isEmpty);

        // Path traversal rejected
        await tester.enterText(input, r'..\..\cmd.exe');
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expect(store.appSettings.pcExcludedExecutables, isEmpty);

        // XSS literal rejected
        await tester.enterText(input, '<script>alert(1)</script>.exe');
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expect(store.appSettings.pcExcludedExecutables, isEmpty);

        // Valid Korean/English exe accepted and normalized
        await tester.enterText(input, 'KeePass');
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expect(store.appSettings.pcExcludedExecutables, ['KeePass.exe']);

        // Case-insensitive duplicate rejected
        await tester.enterText(input, 'keepass.exe');
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expect(store.appSettings.pcExcludedExecutables, ['KeePass.exe']);

        // Long 64-char unbroken token handled with zero overflow
        final longExe = '${'A' * 60}.exe';
        await tester.enterText(input, longExe);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MobilePermissionsSectionCard renders cleanly on Fold Cover 344x882 @ 1.3x, Slab 390x844, Cover Land 882x344, Unfolded 768x900',
      (tester) async {
        final store = TdayStore(seed: false);
        final simCollector = SimulatedCollectorBridge(
          postNotificationsGranted: true,
          listenerEnabled: true,
          foregroundLocationGranted: true,
          backgroundLocationGranted: true,
        )..setUsageAccessGranted(false);

        final postures = [
          (size: const Size(344, 882), scale: 1.3, name: 'cover_port_1.3x'),
          (size: const Size(390, 844), scale: 1.0, name: 'slab_port'),
          (size: const Size(882, 344), scale: 1.0, name: 'cover_land'),
          (size: const Size(768, 900), scale: 1.0, name: 'unfolded'),
        ];

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          for (final p in postures) {
            tester.view.physicalSize = p.size;
            tester.view.devicePixelRatio = 1.0;
            tester.platformDispatcher.textScaleFactorTestValue = p.scale;
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  tdayStoreSourceProvider.overrideWithValue(store),
                  collectorBridgeProvider.overrideWithValue(simCollector),
                ],
                child: MaterialApp(
                  theme: TdayTheme.light,
                  darkTheme: TdayTheme.dark,
                  themeMode: mode,
                  home: const Scaffold(
                    body: SingleChildScrollView(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: MobilePermissionsSectionCard(),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text('모바일 앱 사용·화면 기록 수집'), findsOneWidget);
            expect(find.text('권한 필요'), findsOneWidget);
            expect(find.text('사용정보 접근 권한 허용'), findsOneWidget);
            expect(
              tester.takeException(),
              isNull,
              reason: 'Overflow/error on ${p.name} ($mode)',
            );
          }
        }
      },
    );

    test(
      'TimelineSourceCounts handles zero and high-volume counts cleanly',
      () {
        const zero = TimelineSourceCounts(
          mobileSessions: 0,
          pcSessions: 0,
          voiceTranscripts: 0,
          payments: 0,
        );
        expect(
          zero.toKoreanSummary(),
          '모바일 기록 0건 · PC 활동 0건 · 워치 음성 0건 · 결제 0건 반영',
        );
        const large = TimelineSourceCounts(
          mobileSessions: 142,
          pcSessions: 98,
          voiceTranscripts: 36,
          payments: 19,
        );
        expect(
          large.toKoreanSummary(),
          '모바일 기록 142건 · PC 활동 98건 · 워치 음성 36건 · 결제 19건 반영',
        );
      },
    );

    test('AppSettings defaults pcLaunchAtStartup to true and preserves explicit false', () {
      const defaults = AppSettings();
      expect(defaults.pcLaunchAtStartup, isTrue);
      expect(defaults.pcLaunchAtStartupConfigured, isFalse);

      // Legacy snapshot without pcLaunchAtStartupConfigured upgrades to true.
      final upgraded = AppSettings.fromJson(const {'pcLaunchAtStartup': false});
      expect(upgraded.pcLaunchAtStartup, isTrue);
      expect(upgraded.pcLaunchAtStartupConfigured, isFalse);

      // Explicit user opt-out is preserved.
      final optedOut = AppSettings.fromJson(const {
        'pcLaunchAtStartup': false,
        'pcLaunchAtStartupConfigured': true,
      });
      expect(optedOut.pcLaunchAtStartup, isFalse);
      expect(optedOut.pcLaunchAtStartupConfigured, isTrue);
    });
  });
}
