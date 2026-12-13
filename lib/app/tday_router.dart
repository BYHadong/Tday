import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/navigation/navigation.dart';
import '../features/calendar/presentation/calendar_screen.dart';
import '../features/export_import/presentation/export_import_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/insights/presentation/stats_screen.dart';
import '../features/ledger/presentation/ledger_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/pairing/presentation/pairing_screen.dart';
import '../features/search/presentation/ai_search_screen.dart';
import '../features/settings/presentation/categories_screen.dart';
import '../features/settings/presentation/llm_settings_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/timeline/presentation/timeline_screen.dart';
import 'app_lock.dart';
import 'tday_lock_screen.dart';
import 'tday_shell.dart';

/// The app's one [GoRouter].
///
/// - Onboarding (SCR-001) and the PIN lock sit outside the shell.
/// - Every other screen is a child of one [ShellRoute], so the adaptive shell
///   (bottom bar / rail / sidebar) stays while its body changes.
/// - The router re-runs [tdayRedirect] whenever the lock state changes.
final tdayRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(appLockProvider, (_, _) => refresh.value++);

  final router = GoRouter(
    initialLocation: tdayInitialLocation(
      deepLink: ref.read(initialDeepLinkProvider),
      hasCompletedOnboarding: ref
          .read(tdayStoreProvider)
          .appSettings
          .hasCompletedOnboarding,
    ),
    refreshListenable: refresh,
    redirect: (context, state) =>
        tdayRedirect(isLocked: ref.read(appLockProvider), uri: state.uri),
    onException: (context, state, router) => router.go(TdayRoute.home),
    routes: tdayRoutes,
  );

  // `?state=` drives the QA screen-state override. The update is deferred to
  // a microtask because Riverpod forbids changing providers mid-build.
  void syncStateMode() {
    final uri = router.state.uri;
    scheduleMicrotask(() {
      if (!ref.mounted) return;
      ref.read(uiStateModeProvider.notifier).set(TdayRoute.stateModeOf(uri));
    });
  }

  router.routerDelegate.addListener(syncStateMode);
  ref.onDispose(() {
    router.routerDelegate.removeListener(syncStateMode);
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// Where the app opens: the deep link if there is one, otherwise onboarding
/// until it has been completed once, otherwise home.
String tdayInitialLocation({
  required String deepLink,
  required bool hasCompletedOnboarding,
}) {
  if (deepLink.trim().isNotEmpty) return TdayRoute.normalize(deepLink);
  return hasCompletedOnboarding ? TdayRoute.home : TdayRoute.onboarding;
}

/// Sends every location to the lock screen while [isLocked], remembering the
/// location in `?from=`, and back to it once unlocked.
String? tdayRedirect({required bool isLocked, required Uri uri}) {
  final isOnLock = uri.path == TdayRoute.lock;
  if (isLocked) {
    if (isOnLock) return null;
    return Uri(
      path: TdayRoute.lock,
      queryParameters: {TdayRoute.fromQuery: uri.toString()},
    ).toString();
  }
  if (isOnLock) {
    return uri.queryParameters[TdayRoute.fromQuery] ?? TdayRoute.home;
  }
  return null;
}

/// Route table. Paths come from [TdayRoute].
final List<RouteBase> tdayRoutes = [
  GoRoute(path: '/', redirect: (context, state) => TdayRoute.home),
  GoRoute(
    path: TdayRoute.onboarding,
    builder: (context, state) => const OnboardingScreen(),
  ),
  GoRoute(
    path: TdayRoute.lock,
    builder: (context, state) => const TdayLockRoute(),
  ),
  ShellRoute(
    builder: (context, state, child) =>
        TdayShell(location: state.uri.path, child: child),
    routes: [
      _page(TdayRoute.home, const HomeScreen()),
      _page(TdayRoute.calendar, const CalendarScreen()),
      _page(TdayRoute.timeline, const TimelineScreen()),
      _page(TdayRoute.ledger, const LedgerScreen()),
      _page(TdayRoute.stats, const StatsScreen()),
      _page(TdayRoute.search, const AiSearchScreen()),
      _page(TdayRoute.exportImport, const ExportImportScreen()),
      _page(TdayRoute.settings, const SettingsScreen()),
      _page(TdayRoute.categories, const CategoriesScreen()),
      _page(TdayRoute.llm, const LlmSettingsScreen()),
      _page(TdayRoute.pairing, const PairingScreen()),
    ],
  ),
];

GoRoute _page(String path, Widget screen) =>
    GoRoute(path: path, builder: (context, state) => screen);
