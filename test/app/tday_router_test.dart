import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/app/app_lock.dart';
import 'package:tday/app/tday_lock_screen.dart';
import 'package:tday/app/tday_router.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/core/widgets/tday_sheets.dart';
import 'package:tday/features/export_import/presentation/export_import_screen.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
import 'package:tday/features/onboarding/presentation/onboarding_screen.dart';
import 'package:tday/features/settings/presentation/categories_screen.dart';
import 'package:tday/features/settings/presentation/settings_screen.dart';

import '../helpers/tday_test_app.dart';

void main() {
  test('the pairing QR scanner is a full-screen route outside the shell', () {
    final topLevel = tdayRoutes.whereType<GoRoute>().map((r) => r.path);
    expect(topLevel, contains(TdayRoute.pairingScan));
  });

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
    test('a cold start with a PIN opens the lock and remembers the page', () {
      final uri = Uri.parse(tdayLockedLocation('/ledger?state=empty'));
      expect(uri.path, TdayRoute.lock);
      expect(uri.queryParameters[TdayRoute.fromQuery], '/ledger?state=empty');
    });

    test('returns to the remembered page after unlock', () {
      expect(
        tdayRedirect(isLocked: false, uri: Uri.parse('/lock?from=%2Fcalendar')),
        '/calendar',
      );
    });

    test('leaves pages alone, locked or not', () {
      expect(tdayRedirect(isLocked: false, uri: Uri.parse('/home')), isNull);
      expect(tdayRedirect(isLocked: true, uri: Uri.parse('/home')), isNull);
      expect(tdayRedirect(isLocked: true, uri: Uri.parse('/lock')), isNull);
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

  testWidgets('quick capture lives in the top bar, not a FAB', (tester) async {
    _usePhoneSize(tester);
    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/timeline'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);

    await tester.tap(find.byTooltip('3초 빠른 기록'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickCaptureSheet), findsOneWidget);
    expect(_navigationBarIsCovered(tester), isTrue);
  });

  testWidgets('timeline add sheet opens above the navigation bar', (
    tester,
  ) async {
    _usePhoneSize(tester);
    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/timeline'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('일과 추가'));
    await tester.pumpAndSettle();
    expect(find.text('새 일과 추가'), findsOneWidget);
    expect(_navigationBarIsCovered(tester), isTrue);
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

  group('resume lock', () {
    TdayStore lockedStore() {
      final store = TdayStore();
      store.updateAppSettings(
        store.appSettings.copyWith(
          hasCompletedOnboarding: true,
          isAppLockEnabled: true,
          pinCodeHash: TdayCrypto.hashPin('1234'),
        ),
      );
      return store;
    }

    Future<void> openUnlocked(WidgetTester tester, String deepLink) async {
      _usePhoneSize(tester);
      await tester.pumpWidget(
        tdayRoutedApp(deepLink: deepLink, store: lockedStore()),
      );
      await tester.pumpAndSettle();
      await _unlock(tester);
    }

    testWidgets('unlocking returns to the pushed page, not its parent', (
      tester,
    ) async {
      await openUnlocked(tester, '#/stats');
      final router = _router(tester)..push(TdayRoute.exportImport);
      await tester.pumpAndSettle();
      expect(find.byType(ExportImportScreen), findsOneWidget);

      await _leaveAndReturn(tester);
      expect(find.byType(TdayLockScreen), findsOneWidget);

      await _unlock(tester);
      expect(find.byType(ExportImportScreen), findsOneWidget);
      expect(router.canPop(), isTrue);
    });

    testWidgets('an open sheet and its input survive the lock', (tester) async {
      await openUnlocked(tester, '#/timeline');
      await tester.tap(find.byTooltip('일과 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '회의 메모');

      await _leaveAndReturn(tester);
      expect(find.byType(TdayLockScreen), findsOneWidget);

      await _unlock(tester);
      expect(find.text('새 일과 추가'), findsOneWidget);
      expect(find.text('회의 메모'), findsOneWidget);
    });

    testWidgets('back on the lock screen does not reveal the page', (
      tester,
    ) async {
      await openUnlocked(tester, '#/ledger');
      await _leaveAndReturn(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TdayLockScreen), findsOneWidget);
    });

    testWidgets('coming back from a screen the app opened does not lock', (
      tester,
    ) async {
      await openUnlocked(tester, '#/ledger');
      externalActivity.expectReturn();
      await _leaveAndReturn(tester);
      expect(find.byType(TdayLockScreen), findsNothing);

      // The next ordinary trip to the background locks again.
      await _leaveAndReturn(tester);
      expect(find.byType(TdayLockScreen), findsOneWidget);
    });

    testWidgets('a brief inactive state (notification shade) does not lock', (
      tester,
    ) async {
      await openUnlocked(tester, '#/ledger');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(TdayLockScreen), findsNothing);
    });
  });

  group('TdayRoute navigation mapping', () {
    test('desktopMenuPathOf maps sub-routes and preserves primary routes', () {
      expect(
        TdayRoute.desktopMenuPathOf(TdayRoute.exportImport),
        TdayRoute.stats,
      );
      expect(
        TdayRoute.desktopMenuPathOf(TdayRoute.categories),
        TdayRoute.settings,
      );
      expect(TdayRoute.desktopMenuPathOf(TdayRoute.llm), TdayRoute.settings);
      expect(
        TdayRoute.desktopMenuPathOf(TdayRoute.pairing),
        TdayRoute.settings,
      );
      for (final primary in [
        TdayRoute.home,
        TdayRoute.calendar,
        TdayRoute.timeline,
        TdayRoute.ledger,
        TdayRoute.stats,
        TdayRoute.search,
        TdayRoute.settings,
      ]) {
        expect(TdayRoute.desktopMenuPathOf(primary), primary);
      }
    });

    test('mobileTabIndexOf maps routes to tab indices or null', () {
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.home), 0);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.calendar), 1);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.timeline), 2);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.ledger), 3);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.stats), 3);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.exportImport), 3);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.settings), 4);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.categories), 4);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.llm), 4);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.pairing), 4);
      expect(TdayRoute.mobileTabIndexOf(TdayRoute.search), isNull);
    });
  });
}

/// Whether a tap at the navigation bar's centre would land on something laid
/// over it (a modal sheet or its barrier) instead of on the bar itself.
bool _navigationBarIsCovered(WidgetTester tester) {
  final bar = find.byType(NavigationBar);
  final center = tester.getCenter(bar);
  final result = HitTestResult();
  tester.binding.hitTestInView(result, center, tester.view.viewId);
  final barBox = tester.renderObject(bar);
  return !result.path.any((entry) => entry.target == barBox);
}

void _usePhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

GoRouter _router(WidgetTester tester) {
  final container = ProviderScope.containerOf(
    tester.element(find.byWidgetPredicate((w) => w is MaterialApp)),
  );
  return container.read(tdayRouterProvider);
}

Future<void> _unlock(WidgetTester tester) async {
  await tester.enterText(
    find.descendant(
      of: find.byType(TdayLockScreen),
      matching: find.byType(TextField),
    ),
    '1234',
  );
  await tester.tap(find.text('잠금 해제'));
  await tester.pumpAndSettle();
}

/// Sends the app to the background and back, as pressing Home and reopening
/// it does.
Future<void> _leaveAndReturn(WidgetTester tester) async {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}
