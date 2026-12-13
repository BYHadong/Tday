import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/app/app_lock.dart';
import 'package:tday/app/tday_lock_screen.dart';
import 'package:tday/app/tday_router.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/platform/tday_crypto.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
import 'package:tday/features/onboarding/presentation/onboarding_screen.dart';
import 'package:tday/features/settings/presentation/categories_screen.dart';
import 'package:tday/features/settings/presentation/settings_screen.dart';

import '../helpers/tday_test_app.dart';

void main() {
  group('tdayInitialLocation', () {
    test('opens onboarding on a first launch without a deep link', () {
      expect(
        tdayInitialLocation(deepLink: '', hasCompletedOnboarding: false),
        TdayRoute.onboarding,
      );
    });

    test('opens home once onboarding has been completed', () {
      expect(
        tdayInitialLocation(deepLink: '', hasCompletedOnboarding: true),
        TdayRoute.home,
      );
    });

    test('keeps a deep link with its query', () {
      expect(
        tdayInitialLocation(
          deepLink: '#/ledger?state=empty',
          hasCompletedOnboarding: false,
        ),
        '/ledger?state=empty',
      );
    });
  });

  group('tdayRedirect', () {
    test('sends a locked app to the lock screen and remembers the page', () {
      final target = tdayRedirect(
        isLocked: true,
        uri: Uri.parse('/ledger?state=empty'),
      );
      final uri = Uri.parse(target!);
      expect(uri.path, TdayRoute.lock);
      expect(uri.queryParameters[TdayRoute.fromQuery], '/ledger?state=empty');
    });

    test('returns to the remembered page after unlock', () {
      expect(
        tdayRedirect(isLocked: false, uri: Uri.parse('/lock?from=%2Fcalendar')),
        '/calendar',
      );
    });

    test('leaves an unlocked page alone', () {
      expect(tdayRedirect(isLocked: false, uri: Uri.parse('/home')), isNull);
    });
  });

  testWidgets('settings menu opens categories and back returns to settings', (
    tester,
  ) async {
    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.tap(find.text('카테고리 관리'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoriesScreen), findsOneWidget);

    final popped = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(popped, isTrue);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('back on a tab other than home goes to home', (tester) async {
    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/calendar'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('first launch shows onboarding and skip goes home for good', (
    tester,
  ) async {
    final store = TdayStore();
    store.updateAppSettings(
      store.appSettings.copyWith(hasCompletedOnboarding: false),
    );
    await tester.pumpWidget(tdayRoutedApp(deepLink: '', store: store));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);

    await tester.tap(find.text('건너뛰기'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(store.appSettings.hasCompletedOnboarding, isTrue);
  });

  testWidgets('PIN lock shows the lock screen and unlocks to the page', (
    tester,
  ) async {
    final store = TdayStore();
    store.updateAppSettings(
      store.appSettings.copyWith(
        hasCompletedOnboarding: true,
        isAppLockEnabled: true,
        pinCodeHash: TdayCrypto.hashPin('1234'),
      ),
    );
    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/ledger', store: store));
    await tester.pumpAndSettle();
    expect(find.byType(TdayLockScreen), findsOneWidget);

    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('잠금 해제'));
    await tester.pumpAndSettle();
    expect(find.byType(TdayLockScreen), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byWidgetPredicate((w) => w is MaterialApp)),
    );
    expect(container.read(appLockProvider), isFalse);
    expect(container.read(tdayRouterProvider).state.uri.path, TdayRoute.ledger);
  });
}
