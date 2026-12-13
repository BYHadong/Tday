import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../theme/tday_theme.dart';
import 'app_lock.dart';
import 'tday_router.dart';

/// Root Tday application widget.
///
/// Must sit under a `ProviderScope` (see `main.dart`). Navigation is owned by
/// [tdayRouterProvider]; this widget only applies the theme and locks the app
/// again when it returns to the foreground.
class TdayApp extends ConsumerStatefulWidget {
  const TdayApp({super.key});

  @override
  ConsumerState<TdayApp> createState() => _TdayAppState();
}

class _TdayAppState extends ConsumerState<TdayApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(appLockProvider.notifier).lockIfEnabled();
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(tdayStoreProvider.select((s) => s.themeMode));
    return MaterialApp.router(
      title: 'Tday',
      debugShowCheckedModeBanner: false,
      theme: TdayTheme.light,
      darkTheme: TdayTheme.dark,
      themeMode: themeMode,
      routerConfig: ref.watch(tdayRouterProvider),
    );
  }
}
