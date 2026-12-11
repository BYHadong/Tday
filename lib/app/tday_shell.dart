import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/widgets/widgets.dart';
import '../theme/tday_theme.dart';
import 'tday_router.dart';

class _NavItem {
  const _NavItem(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;
}

const List<_NavItem> _mobileNavItems = [
  _NavItem(TdayRoute.home, '홈', Icons.home_outlined),
  _NavItem(TdayRoute.calendar, '캘린더', Icons.calendar_today_outlined),
  _NavItem(TdayRoute.timeline, '작성', Icons.edit_note_outlined),
  _NavItem(TdayRoute.ledger, '가계부·통계', Icons.account_balance_wallet_outlined),
  _NavItem(TdayRoute.settings, '설정', Icons.settings_outlined),
];

const List<_NavItem> _desktopNavItems = [
  _NavItem(TdayRoute.home, '홈', Icons.home_outlined),
  _NavItem(TdayRoute.timeline, '타임라인', Icons.view_timeline_outlined),
  _NavItem(TdayRoute.ledger, '가계부', Icons.account_balance_wallet_outlined),
  _NavItem(TdayRoute.calendar, '캘린더', Icons.calendar_today_outlined),
  _NavItem(TdayRoute.stats, '통계', Icons.insights_outlined),
  _NavItem(TdayRoute.search, 'AI 검색', Icons.search),
  _NavItem(TdayRoute.settings, '설정', Icons.settings_outlined),
];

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
      builder: (_) => QuickCaptureSheet(onSaveNote: store.addQuickNote),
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
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final isTablet = width >= 600 && width < 1024;

    if (isDesktop) {
      final selectedIndex = _desktopNavItems
          .indexWhere((item) => item.path == currentPath)
          .clamp(0, _desktopNavItems.length - 1);
      return Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 240,
              child: NavigationDrawer(
                selectedIndex: selectedIndex,
                onDestinationSelected: (i) =>
                    onNavigate(_desktopNavItems[i].path),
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
                  for (final item in _desktopNavItems)
                    NavigationDrawerDestination(
                      icon: Icon(item.icon),
                      label: Text(item.label),
                    ),
                  const Padding(
                    padding: EdgeInsets.all(TdaySpace.s16),
                    child: TdaySyncStatusPill(isConnected: true),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => _openQuickCapture(context),
          tooltip: '3초 빠른 기록',
          child: const Icon(Icons.add),
        ),
      );
    }

    if (isTablet) {
      final selectedIndex = _mobileNavItems
          .indexWhere((item) => item.path == currentPath)
          .clamp(0, _mobileNavItems.length - 1);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Tday'),
          actions: [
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
              selectedIndex: selectedIndex,
              onDestinationSelected: (i) => onNavigate(_mobileNavItems[i].path),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final item in _mobileNavItems)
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
          tooltip: '3초 빠른 기록',
          child: const Icon(Icons.add),
        ),
      );
    }

    final selectedIndex = _mobileNavItems
        .indexWhere((item) => item.path == currentPath)
        .clamp(0, _mobileNavItems.length - 1);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tday'),
        actions: [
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
        tooltip: '3초 빠른 기록',
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (i) => onNavigate(_mobileNavItems[i].path),
        destinations: [
          for (final item in _mobileNavItems)
            NavigationDestination(icon: Icon(item.icon), label: item.label),
        ],
      ),
    );
  }
}
