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
import 'tday_router.dart';
import 'tday_shell.dart';

/// Root Tday application widget with adaptive shell and hash-route support.
class TdayApp extends StatefulWidget {
  const TdayApp({super.key, this.store, this.initialRoute});

  final TdayStore? store;
  final String? initialRoute;

  @override
  State<TdayApp> createState() => _TdayAppState();
}

class _TdayAppState extends State<TdayApp> {
  late final TdayStore _store;
  late String _currentPath;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? TdayStore();
    final fragment = widget.initialRoute ?? Uri.base.fragment;
    final parsed = TdayRoute.parse(fragment);
    _currentPath = parsed.path;
    _store.setUiStateMode(parsed.stateMode);
  }

  void _navigate(String path) {
    final parsed = TdayRoute.parse(path);
    setState(() {
      _currentPath = parsed.path;
    });
    _store.setUiStateMode(parsed.stateMode);
  }

  Widget _buildScreen(String path) {
    return switch (path) {
      TdayRoute.onboarding => const OnboardingScreen(),
      TdayRoute.pairing => const PairingScreen(),
      TdayRoute.home => HomeScreen(store: _store),
      TdayRoute.timeline => TimelineScreen(store: _store),
      TdayRoute.ledger => LedgerScreen(store: _store),
      TdayRoute.calendar => CalendarScreen(store: _store),
      TdayRoute.stats => StatsScreen(store: _store),
      TdayRoute.search => AiSearchScreen(store: _store),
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
        return MaterialApp(
          title: 'Tday',
          debugShowCheckedModeBanner: false,
          theme: TdayTheme.light,
          darkTheme: TdayTheme.dark,
          themeMode: _store.themeMode,
          home: TdayShell(
            currentPath: _currentPath,
            store: _store,
            onNavigate: _navigate,
            body: _buildScreen(_currentPath),
          ),
        );
      },
    );
  }
}
