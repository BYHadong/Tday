import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/app/tday_app.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/theme/tday_theme.dart';

export 'package:tday/core/navigation/navigation.dart' show TdayRoute;

/// Puts [app] under a `ProviderScope` that serves [store] (a fresh seeded
/// store when omitted) and forces the screen state to [mode].
Widget withTdayProviders(
  Widget app, {
  TdayStore? store,
  UiStateMode mode = UiStateMode.content,
}) {
  return ProviderScope(
    overrides: [
      if (store != null) tdayStoreSourceProvider.overrideWithValue(store),
      uiStateModeProvider.overrideWithBuild((ref, notifier) => mode),
    ],
    child: app,
  );
}

/// The whole app (router + shell) opened at [deepLink], e.g. `#/ledger`.
Widget tdayRoutedApp({required String deepLink, TdayStore? store}) {
  return ProviderScope(
    overrides: [
      initialDeepLinkProvider.overrideWithValue(deepLink),
      if (store != null) tdayStoreSourceProvider.overrideWithValue(store),
    ],
    child: const TdayApp(),
  );
}

extension TdayPump on WidgetTester {
  /// `pumpWidget` with [withTdayProviders] around [app].
  Future<void> pumpTday(
    Widget app, {
    TdayStore? store,
    UiStateMode mode = UiStateMode.content,
  }) {
    return pumpWidget(withTdayProviders(app, store: store, mode: mode));
  }
}

/// A router that shows [screen] at `/` and a stub page for every other path,
/// so a test can check where the screen navigated to.
GoRouter screenTestRouter(Widget screen) {
  return GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => screen),
      GoRoute(
        path: '/:target',
        builder: (context, state) => Text('route ${state.uri.path}'),
      ),
    ],
  );
}

/// Current path of [router].
String currentPath(GoRouter router) => router.state.uri.path;

extension TdayRoutedPump on WidgetTester {
  /// Pumps [screen] inside [screenTestRouter] and returns the router.
  Future<GoRouter> pumpRoutedScreen(
    Widget screen, {
    TdayStore? store,
    Size size = const Size(390, 844),
  }) async {
    view.physicalSize = size;
    view.devicePixelRatio = 1.0;
    addTearDown(view.reset);
    final router = screenTestRouter(screen);
    addTearDown(router.dispose);
    await pumpWidget(
      withTdayProviders(
        MaterialApp.router(theme: TdayTheme.light, routerConfig: router),
        store: store,
      ),
    );
    return router;
  }

  /// Changes the forced screen state of the app pumped last.
  void setTdayUiState(UiStateMode mode) {
    final container = ProviderScope.containerOf(
      element(find.byWidgetPredicate((w) => w is MaterialApp).first),
    );
    container.read(uiStateModeProvider.notifier).set(mode);
  }
}
