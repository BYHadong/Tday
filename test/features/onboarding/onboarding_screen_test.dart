import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/onboarding/presentation/onboarding_screen.dart';
import 'package:tday/theme/tday_theme.dart';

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
  testWidgets('OnboardingScreen advances 3 steps with Android 13+ sideload guide', (tester) async {
    var pairingCalled = false;
    await tester.pumpWidget(
      _wrap(
        OnboardingScreen(
          onCompleteToPairing: () => pairingCalled = true,
        ),
      ),
    );

    expect(find.text('1/3'), findsOneWidget);
    expect(find.textContaining('완전 로컬 라이프로그 비서'), findsOneWidget);

    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();

    expect(find.text('2/3'), findsOneWidget);
    expect(find.textContaining('제한된 설정 허용'), findsWidgets);

    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();

    expect(find.text('3/3'), findsOneWidget);
    await tester.tap(find.text('PC 연결하기 (SCR-002)'));
    await tester.pumpAndSettle();
    expect(pairingCalled, isTrue);
  });

  testWidgets('OnboardingScreen renders loading and wide viewport without overflow', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const OnboardingScreen(mode: UiStateMode.loading),
        size: const Size(1440, 900),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
