import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/pairing/presentation/pairing_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

Widget _wrap(Widget child, {Size size = const Size(390, 844)}) {
  return MaterialApp(
    theme: TdayTheme.light,
    darkTheme: TdayTheme.dark,
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: child,
    ),
  );
}

void main() {
  testWidgets('PairingScreen syncs queue and opens diagnostics guide', (
    tester,
  ) async {
    await tester.pumpTday(
      _wrap(
        const PairingScreen(
          queueCount: 14,
          hasNetworkWarning: true,
          initialDevices: [
            PairedDevice(
              id: 'dev_1',
              name: 'Galaxy S25',
              platform: 'Android',
              host: '192.168.0.24',
              port: 42817,
              isConnected: true,
            ),
          ],
        ),
      ),
    );

    expect(find.text('대기 큐: 14건'), findsOneWidget);
    expect(find.textContaining('42817'), findsWidgets);

    await tester.tap(find.text('해결 가이드'));
    await tester.pumpAndSettle();
    expect(find.text('LAN 연결 진단 가이드'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('지금 LAN 동기화'));
    await tester.pumpAndSettle();
    expect(find.text('대기 큐: 0건'), findsOneWidget);
  });

  testWidgets('PairingScreen renders wide desktop layout and error state', (
    tester,
  ) async {
    await tester.pumpTday(
      _wrap(const PairingScreen(), size: const Size(1440, 900)),
    );
    expect(find.text('Tday PC Hub - 기기 연결'), findsOneWidget);

    tester.setTdayUiState(UiStateMode.error);
    await tester.pump();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });
}
