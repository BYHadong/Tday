import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/utils/utils.dart';
import '../core/widgets/widgets.dart';
import '../theme/tday_theme.dart';
import 'tday_router.dart';

class _NavItem {
  const _NavItem(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;
}

/// Adaptive responsive shell (`<600` Bar, `600..1023` Rail, `>=1024` Drawer).
class TdayShell extends StatelessWidget {
  const TdayShell({
    super.key,
    required this.currentPath,
    required this.store,
    required this.onNavigate,
    required this.body,
  });

  final String currentPath;
  final TdayStore store;
  final ValueChanged<String> onNavigate;
  final Widget body;

  void _openQuickCapture(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => QuickCaptureSheet(
        onSaveNote: store.addQuickNote,
        onSaveRichNote: store.addQuickNote,
      ),
    );
  }

  void _toggleTheme() {
    final next = switch (store.themeMode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    store.setThemeMode(next);
  }

  @override
  Widget build(BuildContext context) {
    final s = TdayStrings(languageCode: store.appSettings.languageCode);
    final mobileNavItems = [
      _NavItem(TdayRoute.home, s.home, Icons.home_outlined),
      _NavItem(TdayRoute.calendar, s.calendar, Icons.calendar_today_outlined),
      _NavItem(TdayRoute.timeline, '작성', Icons.edit_note_outlined),
      _NavItem(
        TdayRoute.ledger,
        '가계부·통계',
        Icons.account_balance_wallet_outlined,
      ),
      _NavItem(TdayRoute.settings, s.settings, Icons.settings_outlined),
    ];
    final desktopNavItems = [
      _NavItem(TdayRoute.home, s.home, Icons.home_outlined),
      _NavItem(TdayRoute.calendar, s.calendar, Icons.calendar_today_outlined),
      _NavItem(TdayRoute.timeline, '작성·타임라인', Icons.view_timeline_outlined),
      _NavItem(
        TdayRoute.ledger,
        s.ledger,
        Icons.account_balance_wallet_outlined,
      ),
      _NavItem(TdayRoute.stats, s.stats, Icons.insights_outlined),
      _NavItem(TdayRoute.search, s.search, Icons.search),
      _NavItem(TdayRoute.settings, s.settings, Icons.settings_outlined),
    ];

    final isLan = store.appSettings.isLanConnected;
    final pending = store.pendingQueueCount;
    final syncLabel = isLan
        ? '100% 로컬 처리 · 연결됨'
        : (pending > 0 ? '대기 큐 $pending건' : '100% 로컬 처리');

    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final isTablet = width >= 600 && width < 1024;

    if (isDesktop) {
      final selectedIndex = desktopNavItems
          .indexWhere((item) => item.path == currentPath)
          .clamp(0, desktopNavItems.length - 1);
      return Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 240,
              child: NavigationDrawer(
                selectedIndex: selectedIndex,
                onDestinationSelected: (i) =>
                    onNavigate(desktopNavItems[i].path),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(TdaySpace.s16),
                    child: Row(
                      children: [
                        Text(
                          'Tday',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '테마 전환',
                          onPressed: _toggleTheme,
                          icon: const Icon(Icons.brightness_6_outlined),
                        ),
                      ],
                    ),
                  ),
                  for (final item in desktopNavItems)
                    NavigationDrawerDestination(
                      icon: Icon(item.icon),
                      label: Text(item.label),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(TdaySpace.s16),
                    child: TdaySyncStatusPill(
                      isConnected: isLan,
                      label: syncLabel,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => _openQuickCapture(context),
          tooltip: s.quickCapture,
          child: const Icon(Icons.add),
        ),
      );
    }

    final mobileSelectedIndex = currentPath == TdayRoute.stats
        ? 3
        : mobileNavItems
              .indexWhere((item) => item.path == currentPath)
              .clamp(0, mobileNavItems.length - 1);

    if (isTablet) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Tday'),
          actions: [
            IconButton(
              tooltip: s.search,
              onPressed: () => onNavigate(TdayRoute.search),
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: '테마 전환',
              onPressed: _toggleTheme,
              icon: const Icon(Icons.brightness_6_outlined),
            ),
          ],
        ),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: mobileSelectedIndex,
              onDestinationSelected: (i) => onNavigate(mobileNavItems[i].path),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final item in mobileNavItems)
                  NavigationRailDestination(
                    icon: Icon(item.icon),
                    label: Text(item.label),
                  ),
              ],
            ),
            Expanded(child: body),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => _openQuickCapture(context),
          tooltip: s.quickCapture,
          child: const Icon(Icons.add),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tday'),
        actions: [
          IconButton(
            tooltip: s.search,
            onPressed: () => onNavigate(TdayRoute.search),
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: '테마 전환',
            onPressed: _toggleTheme,
            icon: const Icon(Icons.brightness_6_outlined),
          ),
        ],
      ),
      body: body,
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openQuickCapture(context),
        tooltip: s.quickCapture,
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: mobileSelectedIndex,
        onDestinationSelected: (i) => onNavigate(mobileNavItems[i].path),
        destinations: [
          for (final item in mobileNavItems)
            NavigationDestination(icon: Icon(item.icon), label: item.label),
        ],
      ),
    );
  }
}
