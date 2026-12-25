import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/navigation/navigation.dart';
import '../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../core/platform/google/google_sync_controller.dart';
import '../core/utils/utils.dart';
import '../core/widgets/widgets.dart';
import '../features/calendar/presentation/calendar_shell_state.dart';
import '../features/home/presentation/home_providers.dart';
import '../features/integrations/data/integration_settings.dart';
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

  void _openQuickCapture(BuildContext context, WidgetRef ref, TdayStore store) {
    final selectedHomeDate = ref.read(homeSelectedDateProvider);
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => QuickCaptureSheet(
        initialDate: selectedHomeDate ?? DateTime.now(),
        store: store,
        onSaveNote: store.addQuickNote,
        onSaveRichNote: store.addQuickNote,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(tdayStoreProvider);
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
    final isDesktopHost =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux);
    final syncLabel = formatPcSyncStatusLabel(
      isConnected: isLan,
      pendingCount: pending,
      isDesktopHub: isDesktopHost,
    );

    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final isTablet = width >= 600 && width < 1024;

    if (isDesktop) {
      final cs = Theme.of(context).colorScheme;
      final tt = Theme.of(context).textTheme;
      final tday = context.tdayColors;
      final mappedDesktopPath = TdayRoute.desktopMenuPathOf(currentPath);
      final rawDesktopIndex = desktopNavItems.indexWhere(
        (item) => item.path == mappedDesktopPath,
      );
      final selectedIndex = rawDesktopIndex >= 0 ? rawDesktopIndex : null;

      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              showTdayCommandPalette(context),
        },
        child: Scaffold(
          body: Row(
            children: [
              Container(
                width: 240,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  border: Border(right: BorderSide(color: cs.outlineVariant)),
                ),
                child: NavigationDrawer(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (i) =>
                      context.go(desktopNavItems[i].path),
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        20,
                        TdaySpace.s16,
                        TdaySpace.s16,
                      ),
                      child: TdayBrandHeader(iconSize: 34),
                    ),
                    for (var idx = 0; idx < desktopNavItems.length; idx++)
                      NavigationDrawerDestination(
                        icon: Icon(desktopNavItems[idx].icon),
                        selectedIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 3,
                              height: 22,
                              decoration: BoxDecoration(
                                color: cs.primary,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: TdaySpace.s8),
                            Icon(desktopNavItems[idx].icon, color: cs.primary),
                          ],
                        ),
                        label: Semantics(
                          button: true,
                          selected: selectedIndex == idx,
                          label: desktopNavItems[idx].label,
                          excludeSemantics: true,
                          child: Text(desktopNavItems[idx].label),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TdaySpace.s16,
                        20,
                        TdaySpace.s16,
                        TdaySpace.s16,
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(TdaySpace.s12),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer,
                          borderRadius: BorderRadius.circular(TdayRadius.lg),
                          border: Border.all(
                            color: tday.success.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.verified_user_outlined,
                                  size: 16,
                                  color: cs.onSecondaryContainer,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '100% 로컬 처리',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.labelLarge?.copyWith(
                                      color: cs.onSecondaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: TdaySpace.s4),
                            Text(
                              syncLabel,
                              style: tt.labelSmall?.copyWith(
                                color: cs.onSecondaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    _DesktopTopUtilityBar(
                      currentPath: currentPath,
                      isLan: isLan,
                      pendingCount: pending,
                      quickCaptureTooltip: s.quickCapture,
                      onOpenSearch: () => showTdayCommandPalette(context),
                      onOpenPairing: () => context.push(TdayRoute.pairing),
                      onOpenQuickCapture: () =>
                          _openQuickCapture(context, ref, store),
                      onBackToSettings: () => context.go(TdayRoute.settings),
                    ),
                    Expanded(child: TdayDesktopShellScope(child: body)),
                  ],
                ),
              ),
            ],
          ),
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

    final media = MediaQuery.of(context);
    final gestureClearance = math.max(
      0.0,
      media.systemGestureInsets.bottom - media.viewInsets.bottom,
    );

    final driveEnabled = ref.watch(
      integrationSettingsProvider.select((s) => s.googleDriveBackupEnabled),
    );
    final driveSyncState = ref.watch(googleDriveLiveSyncProvider);
    final cloudSyncAction = driveEnabled
        ? IconButton(
            key: const ValueKey('shell_cloud_sync_button'),
            tooltip: '클라우드 동기화',
            onPressed: driveSyncState.isSyncing
                ? null
                : () =>
                      ref.read(googleDriveLiveSyncProvider.notifier).syncNow(),
            icon: driveSyncState.isSyncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_sync_outlined),
          )
        : null;

    if (isTablet) {
      return Scaffold(
        appBar: AppBar(
          title: const TdayBrandHeader(),
          actions: [
            ?cloudSyncAction,
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TdayAiQuickCaptureButton(
                label: 'AI 작성',
                tooltip: s.quickCapture,
                onPressed: () => _openQuickCapture(context, ref, store),
              ),
            ),
            searchAction,
          ],
        ),
        body: SafeArea(
          top: false,
          maintainBottomViewPadding: true,
          minimum: EdgeInsets.only(bottom: gestureClearance),
          child: Row(
            children: [
              LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: NavigationRail(
                        selectedIndex: mobileIndex,
                        onDestinationSelected: (i) =>
                            context.go(mobileNavItems[i].path),
                        labelType: NavigationRailLabelType.all,
                        destinations: [
                          for (final item in mobileNavItems)
                            NavigationRailDestination(
                              icon: Icon(item.icon),
                              label: Text(item.label),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const TdayBrandHeader(),
        actions: [
          ?cloudSyncAction,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TdayAiQuickCaptureButton(
              label: 'AI 작성',
              tooltip: s.quickCapture,
              onPressed: () => _openQuickCapture(context, ref, store),
            ),
          ),
          searchAction,
        ],
      ),
      body: body,
      bottomNavigationBar: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.08,
        child: mobileIndex != null
            ? NavigationBar(
                selectedIndex: mobileIndex,
                onDestinationSelected: (i) =>
                    context.go(mobileNavItems[i].path),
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
      ),
    );
  }
}

class _DesktopTopUtilityBar extends ConsumerWidget {
  const _DesktopTopUtilityBar({
    required this.currentPath,
    required this.isLan,
    required this.pendingCount,
    required this.quickCaptureTooltip,
    required this.onOpenSearch,
    required this.onOpenPairing,
    required this.onOpenQuickCapture,
    required this.onBackToSettings,
  });

  final String currentPath;
  final bool isLan;
  final int pendingCount;
  final String quickCaptureTooltip;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenPairing;
  final VoidCallback onOpenQuickCapture;
  final VoidCallback onBackToSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final now = DateTime.now().toLocal();
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final dateTitle =
        '오늘, ${now.month}월 ${now.day}일 (${weekdays[now.weekday - 1]})';

    final isSettingsSubRoute =
        currentPath == TdayRoute.categories ||
        currentPath == TdayRoute.integrations ||
        currentPath == TdayRoute.llm ||
        currentPath == TdayRoute.pairing ||
        currentPath == TdayRoute.cloudBackup;

    final title = switch (currentPath) {
      TdayRoute.home => dateTitle,
      TdayRoute.calendar => '캘린더',
      TdayRoute.timeline => '작성 · 일과 타임라인',
      TdayRoute.ledger => '가계부',
      TdayRoute.stats => '통계 · 3축 교차 분석 & 리포트',
      TdayRoute.search => 'AI 검색 · 회고',
      TdayRoute.settings => '설정',
      TdayRoute.categories => '카테고리 관리',
      TdayRoute.integrations => '계정 연동',
      TdayRoute.llm => 'AI 엔진 · BYOK 설정',
      TdayRoute.pairing => 'PC · 모바일 LAN 페어링',
      TdayRoute.cloudBackup => '클라우드 백업 & 복원',
      TdayRoute.exportImport => '리포트 내보내기 · 가져오기',
      _ => 'Tday',
    };

    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s24),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          if (isSettingsSubRoute) ...[
            TextButton.icon(
              onPressed: onBackToSettings,
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('설정'),
            ),
            const SizedBox(width: TdaySpace.s8),
          ],
          Expanded(
            child: currentPath == TdayRoute.calendar
                ? _DesktopCalendarHeaderTitle(ref: ref)
                : currentPath == TdayRoute.home
                ? _DesktopHomeHeaderTitle(ref: ref)
                : Text(
                    title,
                    style: tt.headlineSmall?.tabular.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          InkWell(
            onTap: onOpenSearch,
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: Container(
              width: 248,
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(TdayRadius.full),
                border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.search, size: 18, color: cs.onSurfaceVariant),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: Text(
                      '기록, 지출, 일과 검색…',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(TdayRadius.xs),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Text(
                      'Ctrl K',
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: TdaySpace.s12),
          InkWell(
            onTap: onOpenPairing,
            borderRadius: BorderRadius.circular(TdayRadius.md),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s12),
              decoration: BoxDecoration(
                color: isLan ? cs.secondaryContainer : cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: isLan ? tday.success : cs.outline,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    formatPcSyncStatusLabel(
                      isConnected: isLan,
                      pendingCount: pendingCount,
                      isDesktopHub:
                          !kIsWeb &&
                          (defaultTargetPlatform == TargetPlatform.windows ||
                              defaultTargetPlatform == TargetPlatform.macOS ||
                              defaultTargetPlatform == TargetPlatform.linux),
                    ),
                    style: tt.labelMedium?.tabular.copyWith(
                      color: isLan
                          ? cs.onSecondaryContainer
                          : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: TdaySpace.s12),
          if (ref.watch(
            integrationSettingsProvider.select(
              (s) => s.googleDriveBackupEnabled,
            ),
          )) ...[
            Builder(
              builder: (context) {
                final driveSync = ref.watch(googleDriveLiveSyncProvider);
                return OutlinedButton.icon(
                  key: const ValueKey('desktop_cloud_sync_button'),
                  onPressed: driveSync.isSyncing
                      ? null
                      : () => ref
                            .read(googleDriveLiveSyncProvider.notifier)
                            .syncNow(),
                  icon: driveSync.isSyncing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_sync_outlined, size: 16),
                  label: const Text('클라우드 동기화'),
                );
              },
            ),
            const SizedBox(width: TdaySpace.s8),
          ],
          TdayAiQuickCaptureButton(
            label: 'AI 빠른 작성',
            tooltip: quickCaptureTooltip,
            onPressed: onOpenQuickCapture,
          ),
        ],
      ),
    );
  }
}

class _DesktopCalendarHeaderTitle extends StatelessWidget {
  const _DesktopCalendarHeaderTitle({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final calState = ref.watch(calendarShellProvider);
    final store = ref.watch(tdayStoreProvider);
    final syncState = ref.watch(googleSyncControllerProvider);
    final calendars = syncState.calendars.isNotEmpty
        ? syncState.calendars
        : store.knownGoogleCalendars;
    final selectedIds = store.selectedGoogleCalendarIds;
    final totalProfiles = calendars.isEmpty ? 1 : calendars.length;
    final isAllProfiles =
        calendars.isEmpty ||
        selectedIds.isEmpty ||
        selectedIds.length >= calendars.length;
    final profileText = isAllProfiles
        ? '전체 프로필 ($totalProfiles개)'
        : '선택 프로필 (${selectedIds.length}/$totalProfiles개)';

    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () async {
                final initial =
                    calState.pickedDate ??
                    DateTime(
                      calState.focusedMonth.year,
                      calState.focusedMonth.month,
                      1,
                    );
                final picked = await showTdayDatePicker(
                  context: context,
                  initialDate: initial,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2035),
                );
                if (picked != null) {
                  ref.read(calendarShellProvider.notifier).selectDate(picked);
                }
              },
              borderRadius: BorderRadius.circular(TdayRadius.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s4,
                  vertical: 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${calState.focusedMonth.year}년 ${calState.focusedMonth.month}월',
                      style: tt.headlineSmall?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: TdaySpace.s4),
            IconButton(
              tooltip: '이전 달',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
              iconSize: 18,
              onPressed: () =>
                  ref.read(calendarShellProvider.notifier).changeMonth(-1),
              icon: Icon(
                Icons.chevron_left_rounded,
                color: cs.onSurfaceVariant,
              ),
            ),
            IconButton(
              tooltip: '다음 달',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
              iconSize: 18,
              onPressed: () =>
                  ref.read(calendarShellProvider.notifier).changeMonth(1),
              icon: Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s8),
              child: Text(
                '·',
                style: tt.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            InkWell(
              key: const ValueKey('desktop_calendar_profile_trigger'),
              onTap: () => ref
                  .read(calendarShellProvider.notifier)
                  .toggleProfileDropdown(),
              borderRadius: BorderRadius.circular(TdayRadius.md),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s8,
                  vertical: TdaySpace.s4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      profileText,
                      style: tt.headlineSmall?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s4),
                    Icon(
                      calState.profileDropdownOpen
                          ? Icons.arrow_drop_up_rounded
                          : Icons.arrow_drop_down_rounded,
                      size: 26,
                      color: cs.onSurface,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopHomeHeaderTitle extends StatelessWidget {
  const _DesktopHomeHeaderTitle({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now().toLocal();
    final todayStart = DateTime(now.year, now.month, now.day);
    final selectedRaw = ref.watch(homeSelectedDateProvider);
    final dayStart = selectedRaw != null
        ? DateTime(selectedRaw.year, selectedRaw.month, selectedRaw.day)
        : todayStart;
    final isToday =
        dayStart.year == todayStart.year &&
        dayStart.month == todayStart.month &&
        dayStart.day == todayStart.day;
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final weekday = weekdays[dayStart.weekday - 1];
    final dateText = isToday
        ? '오늘, ${dayStart.month}월 ${dayStart.day}일 ($weekday)'
        : '${dayStart.year}년 ${dayStart.month}월 ${dayStart.day}일 ($weekday)';

    void selectDate(DateTime d) {
      final norm = DateTime(d.year, d.month, d.day);
      if (norm == todayStart) {
        ref.read(homeSelectedDateProvider.notifier).resetToToday();
      } else {
        ref.read(homeSelectedDateProvider.notifier).selectDate(norm);
      }
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '이전 날',
              onPressed: () =>
                  selectDate(dayStart.subtract(const Duration(days: 1))),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            InkWell(
              onTap: () async {
                final picked = await showTdayDatePicker(
                  context: context,
                  initialDate: dayStart,
                  resetDate: todayStart,
                );
                if (picked != null) selectDate(picked);
              },
              borderRadius: BorderRadius.circular(TdayRadius.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s4,
                  vertical: 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dateText,
                      style: tt.headlineSmall?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: '다음 날',
              onPressed: () =>
                  selectDate(dayStart.add(const Duration(days: 1))),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            if (!isToday) ...[
              const SizedBox(width: TdaySpace.s4),
              TextButton(
                onPressed: () =>
                    ref.read(homeSelectedDateProvider.notifier).resetToToday(),
                child: const Text('오늘'),
              ),
            ],
          ],
        ),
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
    final media = MediaQuery.of(context);
    final gestureClearance = math.max(
      0.0,
      media.systemGestureInsets.bottom - media.viewInsets.bottom,
    );
    return Material(
      color: cs.surfaceContainer,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: cs.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          maintainBottomViewPadding: true,
          minimum: EdgeInsets.only(bottom: gestureClearance),
          child: SizedBox(
            height: 74,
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
      ),
    );
  }
}
