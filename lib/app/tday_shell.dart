import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/navigation/navigation.dart';
import '../core/utils/utils.dart';
import '../core/widgets/widgets.dart';
import '../theme/tday_theme.dart';

class _NavItem {
  const _NavItem(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;
}

/// Adaptive responsive shell around every routed screen except onboarding
/// and the lock (`<600` bottom bar, `600..1023` rail, `>=1024` sidebar).
///
/// Destinations switch with `context.go`, so the bar keeps one entry per tab.
/// Back on a tab other than home returns to home; back on home leaves the app.
class TdayShell extends StatelessWidget {
  const TdayShell({super.key, required this.location, required this.child});

  /// Current router path, used to highlight the active destination.
  final String location;

  /// The routed screen.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: location == TdayRoute.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(TdayRoute.home);
      },
      child: _AdaptiveShell(currentPath: location, body: child),
    );
  }
}

/// Scaffold with the adaptive navigation and the top-bar actions: quick
/// capture, search (mobile and tablet) and the theme toggle.
class _AdaptiveShell extends ConsumerWidget {
  const _AdaptiveShell({required this.currentPath, required this.body});

  final String currentPath;
  final Widget body;

  void _openQuickCapture(BuildContext context, TdayStore store) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => QuickCaptureSheet(
        onSaveNote: store.addQuickNote,
        onSaveRichNote: store.addQuickNote,
      ),
    );
  }

  void _toggleTheme(BuildContext context, TdayStore store) {
    final next = switch (store.themeMode) {
      ThemeMode.system =>
        Theme.of(context).brightness == Brightness.dark
            ? ThemeMode.light
            : ThemeMode.dark,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.light,
    };
    store.setThemeMode(next);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(tdayStoreProvider);
    final s = TdayStrings(languageCode: store.appSettings.languageCode);
    final quickCaptureAction = IconButton(
      tooltip: s.quickCapture,
      onPressed: () => _openQuickCapture(context, store),
      icon: const Icon(Icons.note_add_outlined),
    );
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
    final syncLabel = isLan ? '100% 로컬 처리 · 연결됨' : '오프라인 · 대기 큐 $pending건';

    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final isTablet = width >= 600 && width < 1024;

    if (isDesktop) {
      final mappedDesktopPath = TdayRoute.desktopMenuPathOf(currentPath);
      final rawDesktopIndex = desktopNavItems.indexWhere(
        (item) => item.path == mappedDesktopPath,
      );
      final selectedIndex = rawDesktopIndex >= 0 ? rawDesktopIndex : null;
      return Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 240,
              child: NavigationDrawer(
                selectedIndex: selectedIndex,
                onDestinationSelected: (i) =>
                    context.go(desktopNavItems[i].path),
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
                        quickCaptureAction,
                        IconButton(
                          tooltip: '테마 전환',
                          onPressed: () => _toggleTheme(context, store),
                          icon: const Icon(Icons.brightness_6_outlined),
                        ),
                      ],
                    ),
                  ),
                  for (var idx = 0; idx < desktopNavItems.length; idx++)
                    NavigationDrawerDestination(
                      icon: Icon(desktopNavItems[idx].icon),
                      label: Semantics(
                        button: true,
                        selected: selectedIndex == idx,
                        label: desktopNavItems[idx].label,
                        excludeSemantics: true,
                        child: Text(desktopNavItems[idx].label),
                      ),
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
      );
    }

    final mobileIndex = TdayRoute.mobileTabIndexOf(currentPath);
    final isSearchActive = currentPath == TdayRoute.search;
    final searchAction = isSearchActive
        ? IconButton.filledTonal(
            tooltip: s.search,
            onPressed: () {},
            icon: const Icon(Icons.search),
          )
        : IconButton(
            tooltip: s.search,
            onPressed: () => context.push(TdayRoute.search),
            icon: const Icon(Icons.search),
          );

    if (isTablet) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Tday'),
          actions: [
            quickCaptureAction,
            searchAction,
            IconButton(
              tooltip: '테마 전환',
              onPressed: () => _toggleTheme(context, store),
              icon: const Icon(Icons.brightness_6_outlined),
            ),
          ],
        ),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: mobileIndex,
              onDestinationSelected: (i) => context.go(mobileNavItems[i].path),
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
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tday'),
        actions: [
          quickCaptureAction,
          searchAction,
          IconButton(
            tooltip: '테마 전환',
            onPressed: () => _toggleTheme(context, store),
            icon: const Icon(Icons.brightness_6_outlined),
          ),
        ],
      ),
      body: body,
      bottomNavigationBar: mobileIndex != null
          ? NavigationBar(
              selectedIndex: mobileIndex,
              onDestinationSelected: (i) => context.go(mobileNavItems[i].path),
              destinations: [
                for (final item in mobileNavItems)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    label: item.label,
                  ),
              ],
            )
          : _UnselectedMobileNavBar(
              items: mobileNavItems,
              onSelect: (path) => context.go(path),
            ),
    );
  }
}

class _UnselectedMobileNavBar extends StatelessWidget {
  const _UnselectedMobileNavBar({required this.items, required this.onSelect});

  final List<_NavItem> items;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: cs.surfaceContainer,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 80,
          child: Row(
            children: [
              for (final item in items)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: false,
                    label: item.label,
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => onSelect(item.path),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(item.icon, color: cs.onSurfaceVariant),
                          const SizedBox(height: TdaySpace.s4),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
