import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/pairing/data/lan_providers.dart';
import 'package:tday/features/pairing/presentation/client_pairing_view.dart';
import 'package:tday/theme/tday_theme.dart';

void main() {
  group('SimulatedCollectorBridge 3-state VAD baton-pass', () {
    test('enters ARMED_STANDBY when Watch VAD is active, then takes over on stop', () async {
      final bridge = SimulatedCollectorBridge();
      bridge.setWatchVadState(active: true, batteryPct: 82);

      // Initially OFF
      var status = await bridge.getPhoneVoiceCaptureStatus();
      expect(status['vadState'], 'off');
      expect(status['isRecording'], isFalse);
      expect(status['watchVadActive'], isTrue);
      expect(status['watchBatteryPct'], 82);

      // User enables backup while Watch is ACTIVE -> ARMED_STANDBY (no mic recording)
      status = await bridge.togglePhoneVoiceCapture();
      expect(status['vadState'], 'armed_standby');
      expect(status['isRecording'], isFalse);

      // Watch stops (e.g. STOPPED_BATTERY) -> Phone auto takes over (RECORDING)
      bridge.setWatchVadState(active: false, batteryPct: 14);
      status = await bridge.getPhoneVoiceCaptureStatus();
      expect(status['vadState'], 'recording');
      expect(status['isRecording'], isTrue);
      expect(status['watchBatteryPct'], 14);

      // Watch resumes ACTIVE -> Phone hands back cleanly (ARMED_STANDBY)
      bridge.setWatchVadState(active: true, batteryPct: 65);
      status = await bridge.getPhoneVoiceCaptureStatus();
      expect(status['vadState'], 'armed_standby');
      expect(status['isRecording'], isFalse);

      // User disables backup -> OFF
      status = await bridge.togglePhoneVoiceCapture();
      expect(status['vadState'], 'off');
      expect(status['isRecording'], isFalse);
    });
  });

  group('ClientPairingView _PhoneVadOffloadCard UI states', () {
    Future<void> pumpCard(
      WidgetTester tester,
      SimulatedCollectorBridge bridge, {
      Size size = const Size(390, 844),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = TdayStore(seed: false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(store),
            collectorBridgeProvider.overrideWithValue(bridge),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: ClientPairingView(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows 꺼짐 -> 대기 중 -> 꺼짐 when Watch VAD is active', (
      tester,
    ) async {
      final bridge = SimulatedCollectorBridge()
        ..setWatchVadState(active: true, batteryPct: 75);

      await pumpCard(tester, bridge);
      expect(find.text('꺼짐'), findsOneWidget);
      expect(find.text('켜기'), findsOneWidget);

      await tester.tap(find.text('켜기'));
      await tester.pumpAndSettle();

      expect(find.text('대기 중 · 워치 VAD 중단 시 자동 인계 (워치 75%)'), findsOneWidget);
      expect(find.text('끄기'), findsOneWidget);

      await tester.tap(find.text('끄기'));
      await tester.pumpAndSettle();
      expect(find.text('꺼짐'), findsOneWidget);
    });

    testWidgets(
      'shows 백업 녹음 중 when Watch VAD is inactive and no overflow in tight width',
      (tester) async {
        final bridge = SimulatedCollectorBridge()
          ..setWatchVadState(active: false);

        await pumpCard(tester, bridge, size: const Size(344, 882));
        await tester.tap(find.text('켜기'));
        await tester.pumpAndSettle();

        expect(find.text('백업 녹음 중'), findsOneWidget);
        expect(find.text('중지'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
