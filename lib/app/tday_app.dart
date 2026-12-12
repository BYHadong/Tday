import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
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
import '../theme/tday_theme.dart';
import 'tday_lock_screen.dart';
import 'tday_router.dart';
import 'tday_shell.dart';

/// Root Tday application widget with adaptive shell, lock gate, and history stack.
class TdayApp extends StatefulWidget {
  const TdayApp({super.key, this.store, this.initialRoute});

  final TdayStore? store;
  final String? initialRoute;

  @override
  State<TdayApp> createState() => _TdayAppState();
}

class _TdayAppState extends State<TdayApp> with WidgetsBindingObserver {
  late final TdayStore _store;
  late String _currentPath;
  final List<String> _history = [];
  bool _isLocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store = widget.store ?? TdayStore();
    final fragment = widget.initialRoute ?? Uri.base.fragment;
    if (fragment.isEmpty && !_store.appSettings.hasCompletedOnboarding) {
      _currentPath = TdayRoute.onboarding;
    } else {
      final parsed = TdayRoute.parse(fragment);
      _currentPath = parsed.path;
      _store.setUiStateMode(parsed.stateMode);
    }
    _isLocked =
        _store.appSettings.isAppLockEnabled &&
        (_store.appSettings.pinCodeHash?.isNotEmpty ?? false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _store.appSettings.isAppLockEnabled &&
        (_store.appSettings.pinCodeHash?.isNotEmpty ?? false)) {
      setState(() => _isLocked = true);
    }
  }

  void _navigate(String path) {
    final parsed = TdayRoute.parse(path);
    if (parsed.path == _currentPath && parsed.stateMode == _store.uiStateMode) {
      return;
    }
    setState(() {
      _history.add(_currentPath);
      _currentPath = parsed.path;
    });
    _store.setUiStateMode(parsed.stateMode);
  }

  void _handlePop() {
    if (_history.isNotEmpty) {
      setState(() => _currentPath = _history.removeLast());
    } else if (_currentPath != TdayRoute.home) {
      setState(() => _currentPath = TdayRoute.home);
    }
  }

  Widget _buildScreen(String path) {
    return switch (path) {
      TdayRoute.onboarding => const OnboardingScreen(),
      TdayRoute.pairing => const PairingScreen(),
      TdayRoute.home => HomeScreen(
        store: _store,
        onOpenStats: () => _navigate(TdayRoute.stats),
        onOpenPairing: () => _navigate(TdayRoute.pairing),
        onOpenTimeline: (_) => _navigate(TdayRoute.timeline),
        onOpenCalendar: () => _navigate(TdayRoute.calendar),
        onOpenSearch: () => _navigate(TdayRoute.search),
      ),
      TdayRoute.timeline => TimelineScreen(store: _store),
      TdayRoute.ledger => LedgerScreen(
        store: _store,
        onOpenStats: () => _navigate(TdayRoute.stats),
        onOpenExportImport: () => _navigate(TdayRoute.exportImport),
      ),
      TdayRoute.calendar => CalendarScreen(store: _store),
      TdayRoute.stats => StatsScreen(
        store: _store,
        onSwitchToLedger: () => _navigate(TdayRoute.ledger),
        onOpenExport: () => _navigate(TdayRoute.exportImport),
      ),
      TdayRoute.search => AiSearchScreen(
        store: _store,
        onOpenSource: (type, id, date) {
          if (type == 'payment') {
            _navigate(TdayRoute.ledger);
          } else {
            _navigate(TdayRoute.timeline);
          }
        },
      ),
      TdayRoute.exportImport => ExportImportScreen(store: _store),
      TdayRoute.settings => SettingsScreen(store: _store),
      TdayRoute.categories => CategoriesScreen(store: _store),
      TdayRoute.llm => LlmSettingsScreen(store: _store),
      _ => HomeScreen(store: _store),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final canExit = _history.isEmpty && _currentPath == TdayRoute.home;
        return MaterialApp(
          title: 'Tday',
          debugShowCheckedModeBanner: false,
          theme: TdayTheme.light,
          darkTheme: TdayTheme.dark,
          themeMode: _store.themeMode,
          home: _isLocked
              ? TdayLockScreen(
                  expectedHash: _store.appSettings.pinCodeHash ?? '',
                  onUnlocked: () => setState(() => _isLocked = false),
                )
              : PopScope(
                  canPop: canExit,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) _handlePop();
                  },
                  child: TdayShell(
                    currentPath: _currentPath,
                    store: _store,
                    onNavigate: _navigate,
                    body: _buildScreen(_currentPath),
                  ),
                ),
        );
      },
    );
  }
}
