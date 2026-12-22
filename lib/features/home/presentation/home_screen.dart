import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import '../../calendar/presentation/upcoming_todo_bundler.dart';
import 'diary_sheet.dart';
import 'home_widgets.dart';

/// `SCR-003` Home dashboard showing today's budget, active time, timeline, and todos.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, this.clock = defaultClock});

  final Clock clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(tdayStoreProvider);
    final uiMode = ref.watch(uiStateModeProvider);
    final calSummaries = {
      for (final c in ref.watch(googleSyncControllerProvider).calendars)
        c.id: c.summary,
    };
    final now = clock().toLocal();
    final dayStart = DateTime(now.year, now.month, now.day);
    final todayBlocks = _blocksForDay(store, dayStart);
    final upcomingSummary = buildUpcomingHomeBundles(
      allTodos: store.todos,
      nowLocal: now,
      calendarSummariesById: calSummaries,
    );
    final isEmpty =
        uiMode == UiStateMode.content &&
        todayBlocks.isEmpty &&
        store.todos.isEmpty;
    final mode = isEmpty ? UiStateMode.empty : uiMode;

    void openTimeline(String? _) => context.go(TdayRoute.timeline);
    void openStats() => context.push(TdayRoute.stats);
    void openCalendar() => context.go(TdayRoute.calendar);
    void openSubscriptions() => context.go(TdayRoute.ledger);
    void openDiary() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DiaryDetailSheet(initialDate: DateTime.now()),
    );

    final width = MediaQuery.sizeOf(context).width;
    final hideInnerHeader =
        TdayDesktopShellScope.isActive(context) && width >= 1024;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (!hideInnerHeader) ...[
              _HomeHeader(
                now: now,
                isConnected: store.appSettings.isLanConnected,
                pendingSyncCount: store.pendingQueueCount,
                onOpenSearch: () => context.push(TdayRoute.search),
                onOpenPairing: () => context.push(TdayRoute.pairing),
              ),
              if (width >= 600)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: TdaySpace.s16),
                  child: HomeDiaryBriefingCard(),
                ),
            ],
            Expanded(
              child: TdayStateView(
                mode: mode,
                emptyTitle: '오늘 기록이 아직 없습니다',
                emptySubtitle: '첫 일과를 기록해 오늘의 시간과 예산을 확인하세요.',
                onRetry: () => ref
                    .read(uiStateModeProvider.notifier)
                    .set(UiStateMode.content),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 1024;
                    final isMedium = constraints.maxWidth >= 600;
                    if (isWide) {
                      return _DesktopHomeBody(
                        store: store,
                        now: now,
                        dayStart: dayStart,
                        todayBlocks: todayBlocks,
                        upcomingSummary: upcomingSummary,
                        onOpenTimeline: openTimeline,
                        onOpenStats: openStats,
                        onOpenCalendar: openCalendar,
                        onOpenSubscriptions: openSubscriptions,
                        onOpenDiary: openDiary,
                      );
                    }
                    return _CompactHomeBody(
                      store: store,
                      now: now,
                      dayStart: dayStart,
                      todayBlocks: todayBlocks,
                      upcomingSummary: upcomingSummary,
                      isMedium: isMedium,
                      onOpenTimeline: openTimeline,
                      onOpenStats: openStats,
                      onOpenCalendar: openCalendar,
                      onOpenSubscriptions: openSubscriptions,
                      onOpenDiary: openDiary,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<ActivityBlock> _blocksForDay(TdayStore store, DateTime dayStart) {
    final dayEnd = dayStart.add(const Duration(days: 1));
    return store.activities.where((a) {
      final s = a.startUtc.toLocal();
      final e = a.endUtc.toLocal();
      return e.isAfter(dayStart) && s.isBefore(dayEnd);
    }).toList()..sort((a, b) => a.startUtc.compareTo(b.startUtc));
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.now,
    required this.isConnected,
    required this.pendingSyncCount,
    this.onOpenSearch,
    this.onOpenPairing,
  });

  final DateTime now;
  final bool isConnected;
  final int pendingSyncCount;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenPairing;

  @override
  Widget build(BuildContext context) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final weekday = weekdays[now.weekday - 1];
    final dateText = '오늘, ${now.month}월 ${now.day}일 ($weekday)';

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final offlineLabel = isCompact
        ? (pendingSyncCount > 0 ? '대기 $pendingSyncCount건' : '오프라인')
        : '오프라인 · 대기 큐 $pendingSyncCount건';

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s16,
        vertical: TdaySpace.s8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              dateText,
              style: Theme.of(context).textTheme.titleLarge?.tabular
                  .copyWith(fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onOpenSearch != null && !isCompact)
            IconButton(
              onPressed: onOpenSearch,
              tooltip: '검색',
              icon: const Icon(Icons.search),
            ),
          InkWell(
            onTap: onOpenPairing,
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: TdaySyncStatusPill(
              isConnected: isConnected,
              label: isConnected ? null : offlineLabel,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactHomeBody extends StatelessWidget {
  const _CompactHomeBody({
    required this.store,
    required this.now,
    required this.dayStart,
    required this.todayBlocks,
    required this.upcomingSummary,
    required this.isMedium,
    this.onOpenTimeline,
    this.onOpenStats,
    this.onOpenCalendar,
    this.onOpenSubscriptions,
    this.onOpenDiary,
  });

  final TdayStore store;
  final DateTime now;
  final DateTime dayStart;
  final List<ActivityBlock> todayBlocks;
  final UpcomingBundleSummary upcomingSummary;
  final bool isMedium;
  final ValueChanged<String?>? onOpenTimeline;
  final VoidCallback? onOpenStats;
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onOpenSubscriptions;
  final VoidCallback? onOpenDiary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final briefing = _briefingText(todayBlocks.length, upcomingSummary);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s16,
        TdaySpace.s8,
        TdaySpace.s16,
        TdaySpace.listBottom,
      ),
      children: [
        if (!isMedium)
          // Mobile Hero Summary Card (`13:18`)
          Container(
            padding: const EdgeInsets.all(TdaySpace.s12),
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(TdayRadius.lg),
              border: Border.all(
                color: cs.primary.withValues(alpha: 0.45),
                width: 1.25,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SummaryRingsRow(
                  store: store,
                  now: now,
                  ringSize: 64,
                  onOpenStats: onOpenStats,
                ),
                const SizedBox(height: TdaySpace.s8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: TdaySpace.s8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome, size: 15, color: cs.tertiary),
                      const SizedBox(width: TdaySpace.s8),
                      Expanded(
                        child: Text(
                          briefing,
                          style: tt.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (onOpenDiary != null)
                        TextButton(
                          onPressed: onOpenDiary,
                          child: const Text('일기'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else ...[
          _SummaryRingsRow(store: store, now: now, onOpenStats: onOpenStats),
          const SizedBox(height: TdaySpace.s12),
          AiBriefingBanner(
            summary: briefing,
            onTap: () => onOpenTimeline?.call(null),
          ),
        ],
        _QuickNoteInboxCard(store: store),
        const SizedBox(height: TdaySpace.s16),
        if (isMedium)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _TodayTimelineCard(
                  store: store,
                  blocks: todayBlocks,
                  onOpenTimeline: onOpenTimeline,
                ),
              ),
              const SizedBox(width: TdaySpace.s16),
              Expanded(
                child: _UpcomingTodosCard(
                  store: store,
                  summary: upcomingSummary,
                  onOpenCalendar: onOpenCalendar,
                ),
              ),
            ],
          )
        else ...[
          _TodayTimelineCard(
            store: store,
            blocks: todayBlocks,
            isMobileStyled: true,
            onOpenTimeline: onOpenTimeline,
          ),
          const SizedBox(height: TdaySpace.s16),
          _UpcomingTodosCard(
            store: store,
            summary: upcomingSummary,
            onOpenCalendar: onOpenCalendar,
          ),
        ],
        const SizedBox(height: TdaySpace.s16),
        UpcomingSubscriptionsCard(
          subscriptions: store.subscriptions,
          now: now,
          onTap: onOpenSubscriptions,
        ),
      ],
    );
  }
}

class _DesktopHomeBody extends StatelessWidget {
  const _DesktopHomeBody({
    required this.store,
    required this.now,
    required this.dayStart,
    required this.todayBlocks,
    required this.upcomingSummary,
    this.onOpenTimeline,
    this.onOpenStats,
    this.onOpenCalendar,
    this.onOpenSubscriptions,
    this.onOpenDiary,
  });

  final TdayStore store;
  final DateTime now;
  final DateTime dayStart;
  final List<ActivityBlock> todayBlocks;
  final UpcomingBundleSummary upcomingSummary;
  final ValueChanged<String?>? onOpenTimeline;
  final VoidCallback? onOpenStats;
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onOpenSubscriptions;
  final VoidCallback? onOpenDiary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final weeklyTotals = _weeklyTotals(store, dayStart);
    const weeklyLabels = ['D-6', 'D-5', 'D-4', 'D-3', 'D-2', '어제', '오늘'];
    final monthKey = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final budget = store.monthlyTotalBudgetProgress(monthKey);
    final activeMinutes = _todayActiveMinutes(store, now);
    const goalMinutes = 8 * 60;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fillViewport =
            constraints.maxHeight.isFinite && constraints.maxHeight >= 660;
        final row1 = IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: SummaryProgressRing(
                  horizontal: true,
                  title: '월간 예산',
                  valueText: formatKrw(budget.spent),
                  subtitleText: budget.limit > 0
                      ? '목표 ${formatKrw(budget.limit)}'
                      : '예산 설정하기',
                  progress: budget.ratio,
                  ringColor: budget.isOverBudget ? cs.error : cs.primary,
                  onTap: onOpenStats,
                ),
              ),
              const SizedBox(width: TdaySpace.s16),
              Expanded(
                flex: 3,
                child: SummaryProgressRing(
                  horizontal: true,
                  title: '오늘 활동시간',
                  valueText: formatDurationMinutes(activeMinutes),
                  subtitleText: '목표 8시간',
                  progress: activeMinutes / goalMinutes,
                  ringColor: cs.secondary,
                  onTap: onOpenStats,
                ),
              ),
              const SizedBox(width: TdaySpace.s16),
              Expanded(
                flex: 4,
                child: DesktopHomeAiBriefingCard(
                  summary: _briefingText(todayBlocks.length, upcomingSummary),
                  onOpenStats: onOpenStats,
                  onOpenDiary: onOpenDiary,
                ),
              ),
            ],
          ),
        );

        final row2 = Row(
          crossAxisAlignment: fillViewport
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 7,
              child: _TodayTimelineCard(
                store: store,
                blocks: todayBlocks,
                dayStart: dayStart,
                showHorizontalBar: true,
                expandHeight: fillViewport,
                onOpenTimeline: onOpenTimeline,
              ),
            ),
            const SizedBox(width: TdaySpace.s16),
            Expanded(
              flex: 4,
              child: _UpcomingTodosCard(
                store: store,
                summary: upcomingSummary,
                expandHeight: fillViewport,
                onOpenCalendar: onOpenCalendar,
              ),
            ),
          ],
        );

        final row3 = Row(
          crossAxisAlignment: fillViewport
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 7,
              child: WeeklySpendingTrendCard(
                dailyTotals: weeklyTotals,
                labels: weeklyLabels,
                expandHeight: fillViewport,
                onOpenStats: onOpenStats,
              ),
            ),
            const SizedBox(width: TdaySpace.s16),
            Expanded(
              flex: 4,
              child: UpcomingSubscriptionsCard(
                subscriptions: store.subscriptions,
                now: now,
                expandHeight: fillViewport,
                onTap: onOpenSubscriptions,
              ),
            ),
          ],
        );

        if (fillViewport) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row1,
                _QuickNoteInboxCard(store: store),
                const SizedBox(height: TdaySpace.s16),
                Expanded(flex: 5, child: row2),
                const SizedBox(height: TdaySpace.s16),
                Expanded(flex: 4, child: row3),
              ],
            ),
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row1,
              _QuickNoteInboxCard(store: store),
              const SizedBox(height: TdaySpace.s16),
              row2,
              const SizedBox(height: TdaySpace.s16),
              row3,
            ],
          ),
        );
      },
    );
  }

  List<int> _weeklyTotals(TdayStore store, DateTime todayStart) {
    return List.generate(7, (index) {
      final day = todayStart.subtract(Duration(days: 6 - index));
      final next = day.add(const Duration(days: 1));
      return store.payments
          .where((p) {
            final t = p.timestampUtc.toLocal();
            return !t.isBefore(day) && t.isBefore(next) && !p.isCancelled;
          })
          .fold<int>(0, (sum, p) => sum + p.effectiveAmount);
    });
  }
}

class _SummaryRingsRow extends StatelessWidget {
  const _SummaryRingsRow({
    required this.store,
    required this.now,
    this.ringSize = 84,
    this.onOpenStats,
  });

  final TdayStore store;
  final DateTime now;
  final double ringSize;
  final VoidCallback? onOpenStats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final monthKey = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final budget = store.monthlyTotalBudgetProgress(monthKey);
    final activeMinutes = _todayActiveMinutes(store, now);
    const goalMinutes = 8 * 60;

    return Row(
      children: [
        Expanded(
          child: SummaryProgressRing(
            title: '월간 예산',
            valueText: formatKrw(budget.spent),
            subtitleText: budget.limit > 0
                ? '목표 ${formatKrw(budget.limit)}'
                : '예산 설정하기',
            progress: budget.ratio,
            ringSize: ringSize,
            ringColor: budget.isOverBudget ? cs.error : cs.primary,
            onTap: onOpenStats,
          ),
        ),
        const SizedBox(width: TdaySpace.s12),
        Expanded(
          child: SummaryProgressRing(
            title: '오늘 활동시간',
            valueText: formatDurationMinutes(activeMinutes),
            subtitleText: '목표 8시간',
            progress: activeMinutes / goalMinutes,
            ringSize: ringSize,
            ringColor: cs.secondary,
            onTap: onOpenStats,
          ),
        ),
      ],
    );
  }
}

int _todayActiveMinutes(TdayStore store, DateTime nowLocal) {
  final targetKey = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
  var total = 0;
  for (final block in store.activities) {
    final split = splitActivityByDay(block, useLocal: true);
    total += split[targetKey] ?? 0;
  }
  return total;
}

class _TodayTimelineCard extends StatelessWidget {
  const _TodayTimelineCard({
    required this.store,
    required this.blocks,
    this.dayStart,
    this.showHorizontalBar = false,
    this.isMobileStyled = false,
    this.expandHeight = false,
    this.onOpenTimeline,
  });

  final TdayStore store;
  final List<ActivityBlock> blocks;
  final DateTime? dayStart;
  final bool showHorizontalBar;
  final bool isMobileStyled;
  final bool expandHeight;
  final ValueChanged<String?>? onOpenTimeline;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      shape: isMobileStyled
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(TdayRadius.lg),
              side: BorderSide(color: cs.primary.withValues(alpha: 0.35)),
            )
          : null,
      child: Padding(
        padding: EdgeInsets.all(showHorizontalBar ? 20 : TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '오늘의 타임라인',
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => onOpenTimeline?.call(null),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('편집'),
                ),
              ],
            ),
            if (showHorizontalBar && dayStart != null) ...[
              const SizedBox(height: TdaySpace.s12),
              HorizontalDayTimelineBar(
                blocks: blocks,
                categoriesById: store.categoriesById,
                dayStartLocal: dayStart!,
              ),
              const SizedBox(height: TdaySpace.s12),
            ] else if (blocks.isNotEmpty) ...[
              const SizedBox(height: TdaySpace.s4),
              CompactMobileTimeline3Ruler(
                activeHour: blocks.last.startUtc.toLocal().hour,
              ),
              const SizedBox(height: TdaySpace.s8),
            ],
            if (blocks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: TdaySpace.s12),
                child: FilledButton.tonalIcon(
                  onPressed: () => onOpenTimeline?.call(null),
                  icon: const Icon(Icons.add),
                  label: const Text('오늘 첫 일과 기록'),
                ),
              )
            else if (expandHeight)
              Expanded(
                child: Scrollbar(
                  child: ListView(
                    children: [
                      for (final block in blocks)
                        _buildBlockTile(context, cs, tt, block),
                    ],
                  ),
                ),
              )
            else
              for (final block in blocks.take(5))
                _buildBlockTile(context, cs, tt, block),
          ],
        ),
      ),
    );
  }

  Widget _buildBlockTile(
    BuildContext context,
    ColorScheme cs,
    TextTheme tt,
    ActivityBlock block,
  ) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: () => onOpenTimeline?.call(block.id),
      leading: Builder(
        builder: (context) {
          final cat = store.categoriesById[block.categoryId];
          return TdayCategoryBadgeAvatar(
            tone: cat?.tone ?? TdayTone.sky,
            iconName: cat?.iconName ?? 'label',
            categoryName: cat?.name,
            size: 36,
          );
        },
      ),
      title: Row(
        children: [
          Expanded(child: Text(block.title)),
          if (block.crossesLocalMidnight)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: cs.tertiaryContainer,
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
              child: Text(
                '자정 연결',
                style: tt.labelSmall?.copyWith(color: cs.onTertiaryContainer),
              ),
            ),
        ],
      ),
      subtitle: Text(
        block.crossesLocalMidnight
            ? '${_hhmm(block.startUtc.toLocal())}~익일 ${_hhmm(block.endUtc.toLocal())}'
            : '${_hhmm(block.startUtc.toLocal())}~${_hhmm(block.endUtc.toLocal())}',
        style: tt.bodySmall?.tabular.copyWith(color: cs.onSurfaceVariant),
      ),
      trailing: _BlockExpenseText(
        payments: store.payments
            .where((p) => p.activityBlockId == block.id)
            .toList(),
      ),
    );
  }

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

class _BlockExpenseText extends StatelessWidget {
  const _BlockExpenseText({required this.payments});

  final List<PaymentLog> payments;

  @override
  Widget build(BuildContext context) {
    final total = payments
        .where((p) => !p.isCancelled)
        .fold<int>(0, (sum, p) => sum + p.effectiveAmount);
    if (total <= 0) return const SizedBox.shrink();
    return Text(
      formatKrw(total),
      style: Theme.of(context).textTheme.labelLarge?.tabular,
    );
  }
}

class _UpcomingTodosCard extends StatelessWidget {
  const _UpcomingTodosCard({
    required this.store,
    required this.summary,
    this.expandHeight = false,
    this.onOpenCalendar,
  });

  final TdayStore store;
  final UpcomingBundleSummary summary;
  final bool expandHeight;
  final VoidCallback? onOpenCalendar;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final tday = context.tdayColors;
    final entries = summary.entries;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '다가오는 Todo (${entries.length})',
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onOpenCalendar != null)
                  TextButton(
                    onPressed: onOpenCalendar,
                    child: const Text('전체'),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            if (entries.isEmpty)
              Text(
                '모든 할 일을 완료했습니다!',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              )
            else if (expandHeight)
              Expanded(
                child: Scrollbar(
                  child: ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, i) => _UpcomingBundleRow(
                      entry: entries[i],
                      badgeBg: _pastelBg(tday, entries[i].keyword.tone),
                      badgeFg: tday.onPastel,
                      onToggleTodo: () =>
                          store.toggleTodo(entries[i].primaryItem.id),
                      onOpenBundle: () => showUpcomingBundleDetailSheet(
                        context,
                        entries[i],
                        onOpenCalendar: onOpenCalendar,
                      ),
                    ),
                  ),
                ),
              )
            else
              for (var i = 0; i < entries.take(6).length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _UpcomingBundleRow(
                  entry: entries[i],
                  badgeBg: _pastelBg(tday, entries[i].keyword.tone),
                  badgeFg: tday.onPastel,
                  onToggleTodo: () =>
                      store.toggleTodo(entries[i].primaryItem.id),
                  onOpenBundle: () => showUpcomingBundleDetailSheet(
                    context,
                    entries[i],
                    onOpenCalendar: onOpenCalendar,
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }

  Color _pastelBg(TdayColors c, TdayTone tone) => switch (tone) {
    TdayTone.sky => c.sky,
    TdayTone.mint => c.mint,
    TdayTone.lavender => c.lavender,
    TdayTone.peach => c.peach,
    TdayTone.pink => c.pink,
    TdayTone.lemon => c.lemon,
    TdayTone.coral => c.coral,
  };
}

class _UpcomingBundleRow extends StatelessWidget {
  const _UpcomingBundleRow({
    required this.entry,
    required this.badgeBg,
    required this.badgeFg,
    required this.onToggleTodo,
    required this.onOpenBundle,
  });

  final UpcomingBundledItem entry;
  final Color badgeBg;
  final Color badgeFg;
  final VoidCallback onToggleTodo;
  final VoidCallback onOpenBundle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return InkWell(
      onTap: entry.showCheckbox ? onToggleTodo : onOpenBundle,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
        child: Row(
          children: [
            if (entry.showCheckbox) ...[
              SizedBox(
                width: 28,
                height: 28,
                child: Checkbox(
                  value: entry.primaryItem.isCompleted,
                  onChanged: (_) => onToggleTodo(),
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
            ],
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(TdayRadius.md),
              ),
              child: Icon(entry.keyword.icon, size: 17, color: badgeFg),
            ),
            const SizedBox(width: TdaySpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    entry.subtitle,
                    style: tt.bodySmall?.tabular.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (entry.badgeText != null) ...[
              const SizedBox(width: TdaySpace.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: entry.keyword == UpcomingKeywordCategory.birthday
                      ? badgeBg
                      : cs.primaryContainer,
                  borderRadius: BorderRadius.circular(TdayRadius.xs),
                ),
                child: Text(
                  entry.badgeText!,
                  style: tt.labelSmall?.tabular.copyWith(
                    color: entry.keyword == UpcomingKeywordCategory.birthday
                        ? badgeFg
                        : cs.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            if (!entry.showCheckbox) ...[
              const SizedBox(width: TdaySpace.s4),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: cs.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _briefingText(int blockCount, UpcomingBundleSummary summary) {
  return '오늘 일과 $blockCount건, 할 일 ${summary.activeTodoCount}건 · 예정 ${summary.upcomingScheduleSeriesCount}건이 있습니다.';
}

class _QuickNoteInboxCard extends StatelessWidget {
  const _QuickNoteInboxCard({required this.store});

  final TdayStore store;

  @override
  Widget build(BuildContext context) {
    final notes = store.quickNotes.where((n) => !n.isProcessed).toList();
    if (notes.isEmpty) return const SizedBox.shrink();
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: TdaySpace.s12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('빠른 메모 인박스 (${notes.length})', style: tt.titleSmall),
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s8,
                children: [
                  for (final note in notes.take(4))
                    InputChip(
                      label: Text(switch (note.amount) {
                        null => note.content,
                        final amount =>
                          '${note.content} · ${formatKrw(amount)}',
                      }),
                      onPressed: () =>
                          store.convertQuickNoteToActivity(note.id),
                      deleteIcon: const Icon(Icons.payments_outlined, size: 16),
                      deleteButtonTooltipMessage: '지출로 전환',
                      onDeleted: () => store.convertQuickNoteToPayment(note.id),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
