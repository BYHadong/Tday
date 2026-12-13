import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/tday_crypto.dart';
import 'package:tday/features/onboarding/presentation/onboarding_screen.dart';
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
  testWidgets(
    'OnboardingScreen advances 3 steps with Android 13+ sideload guide',
    (tester) async {
      final store = TdayStore();
      final router = await tester.pumpRoutedScreen(
        const OnboardingScreen(),
        store: store,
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
      await tester.tap(find.text('PC 연결하기'));
      await tester.pumpAndSettle();
      expect(currentPath(router), TdayRoute.pairing);
      expect(store.appSettings.hasCompletedOnboarding, isTrue);
    },
  );

  testWidgets(
    'OnboardingScreen renders loading and wide viewport without overflow',
    (tester) async {
      await tester.pumpTday(
        mode: UiStateMode.loading,
        _wrap(const OnboardingScreen(), size: const Size(1440, 900)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    },
  );

  testWidgets('reopened onboarding skipped from settings keeps the PIN lock', (
    tester,
  ) async {
    final store = TdayStore();
    final pinHash = TdayCrypto.hashPin('1234');
    store.updateAppSettings(
      store.appSettings.copyWith(
        hasCompletedOnboarding: true,
        isAppLockEnabled: true,
        pinCodeHash: pinHash,
      ),
    );
    final router = await tester.pumpRoutedScreen(
      const OnboardingScreen(),
      store: store,
    );

    await tester.tap(find.text('건너뛰기'));
    await tester.pumpAndSettle();

    expect(currentPath(router), TdayRoute.home);
    expect(store.appSettings.isAppLockEnabled, isTrue);
    expect(store.appSettings.pinCodeHash, pinHash);
  });
}
