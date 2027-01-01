import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/services/missing_diary_scanner.dart';
import '../../../core/services/quick_capture_parser.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import '../../calendar/presentation/calendar_widgets.dart';
import '../../calendar/presentation/todo_authoring_modal.dart';
import '../../calendar/presentation/upcoming_todo_bundler.dart';
import '../../ledger/presentation/ledger_dialogs.dart';
import '../../timeline/presentation/block_editor_modal.dart';
import '../../timeline/presentation/timeline_authoring_hub.dart';
import '../../timeline/presentation/timeline_widgets.dart';
import 'diary_sheet.dart';
import 'home_providers.dart';
import 'home_widgets.dart';
import 'pc_missing_diary_card.dart';
import 'sleep_suggestion_card.dart';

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
    final todayStart = DateTime(now.year, now.month, now.day);
    final selectedRaw = ref.watch(homeSelectedDateProvider);
    final dayStart = selectedRaw != null
        ? DateTime(selectedRaw.year, selectedRaw.month, selectedRaw.day)
        : todayStart;
    final isToday =
        dayStart.year == todayStart.year &&
        dayStart.month == todayStart.month &&
        dayStart.day == todayStart.day;
    final effectiveNow = isToday
        ? now
        : DateTime(dayStart.year, dayStart.month, dayStart.day, 12, 0);
    final todayBlocks = _blocksForDay(store, dayStart);
    final upcomingSummary = buildUpcomingHomeBundles(
      allTodos: store.todos,
      nowLocal: effectiveNow,
      calendarSummariesById: calSummaries,
    );
    final isPcDesktop = isPcDesktopPlatform();
    final isEmpty =
        uiMode == UiStateMode.content &&
        store.activities.isEmpty &&
        store.todos.isEmpty &&
        store.quickNotes.isEmpty &&
        !(isPcDesktop && store.deviceActivitySessions.isNotEmpty);
    final mode = isEmpty ? UiStateMode.empty : uiMode;

    void openTimeline(String? _) => context.go(TdayRoute.timeline);
    void openStats() => context.push(TdayRoute.stats);
    void openCalendar() => context.go(TdayRoute.calendar);
    void openSubscriptions() => context.go(TdayRoute.ledger);
    final openDiary = isPcDesktop
        ? () => showTdayAuthoringModal<void>(
            context: context,
            builder: (_) => DiaryDetailSheet(initialDate: dayStart),
          )
        : null;
    void selectDate(DateTime d) {
      final norm = DateTime(d.year, d.month, d.day);
      if (norm == todayStart) {
        ref.read(homeSelectedDateProvider.notifier).resetToToday();
      } else {
        ref.read(homeSelectedDateProvider.notifier).selectDate(norm);
      }
    }

    Future<void> pickHomeDate() async {
      final picked = await showTdayDatePicker(
        context: context,
        initialDate: dayStart,
        resetDate: todayStart,
      );
      if (picked != null) {
        selectDate(picked);
      }
    }

    final unlinkedPayments = store.payments
        .where(
          (p) =>
              !p.isDeleted && p.activityBlockId == null && !p.skipActivityLink,
        )
        .toList();

    void openUnlinkedTray() {
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        builder: (ctx) => Consumer(
          builder: (ctx, sheetRef, _) {
            final liveStore = sheetRef.watch(tdayStoreProvider);
            final liveUnlinked = liveStore.payments
                .where(
                  (p) =>
                      !p.isDeleted &&
                      p.activityBlockId == null &&
                      !p.skipActivityLink,
                )
                .toList();
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(TdaySpace.s16),
                child: SingleChildScrollView(
                  child: NotificationLinkTray(
                    unlinkedPayments: liveUnlinked,
                    onTapLink: (payment) {
                      Navigator.of(ctx).pop();
                      if (todayBlocks.isEmpty) {
                        showTdaySnackBar(
                          context,
                          message: '먼저 일과 블록을 추가해 주세요.',
                        );
                        return;
                      }
                      showDialog<void>(
                        context: context,
                        builder: (dlgCtx) => AlertDialog(
                          title: Text('${payment.merchant} 연결할 일과 선택'),
                          content: SizedBox(
                            width: 320,
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final b in todayBlocks)
                                    ListTile(
                                      title: Text(b.title),
                                      onTap: () {
                                        liveStore.upsertPayment(
                                          payment.copyWith(
                                            activityBlockId: b.id,
                                          ),
                                        );
                                        Navigator.of(dlgCtx).pop();
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    onDismissLink: (p) {
                      liveStore.dismissPaymentLink(p.id);
                      final messenger = ScaffoldMessenger.maybeOf(context);
                      showTdayMessengerSnackBar(
                        messenger,
                        message: '${p.merchant} 알림을 목록에서 숨겼습니다.',
                        action: SnackBarAction(
                          label: '되돌리기',
                          onPressed: () =>
                              liveStore.restorePaymentLinkDismiss(p.id),
                        ),
                      );
                    },
                    onAddManualPayment: () {
                      Navigator.of(ctx).pop();
                      showTdayAuthoringModal<void>(
                        context: context,
                        builder: (_) => ManualExpenseAddDialog(
                          store: liveStore,
                          initialDate: dayStart,
                        ),
                      );
                    },
                    onEditPayment: (p) {
                      Navigator.of(ctx).pop();
                      showTdayAuthoringModal<void>(
                        context: context,
                        builder: (_) =>
                            PaymentEditDialog(store: liveStore, payment: p),
                      );
                    },
                    onDeletePayment: (p) {
                      liveStore.deletePayment(p.id);
                      final messenger = ScaffoldMessenger.maybeOf(context);
                      showTdayMessengerSnackBar(
                        messenger,
                        message: '${p.merchant} 지출을 삭제했습니다.',
                        action: SnackBarAction(
                          label: '되돌리기',
                          onPressed: () => liveStore.restorePayment(p.id),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    final quickAuthoringHub = TimelineQuickAuthoringHubCard(
      quickNotes: store.quickNotes.where((n) => !n.isProcessed).toList(),
      unlinkedCount: unlinkedPayments.length,
      onTapUnlinkedBanner: openUnlinkedTray,
      onAuthorTodo: () => showTdayAuthoringModal<void>(
        context: context,
        builder: (_) => TodoAuthoringModal(
          store: store,
          initialDate: dayStart,
          initialTab: CalendarDetailTab.todo,
        ),
      ),
      onAuthorSchedule: () => showTdayAuthoringModal<void>(
        context: context,
        builder: (_) => TodoAuthoringModal(
          store: store,
          initialDate: dayStart,
          initialTab: CalendarDetailTab.schedule,
        ),
      ),
      onAuthorHabit: () => showTdayAuthoringModal<void>(
        context: context,
        builder: (_) => TodoAuthoringModal(
          store: store,
          initialDate: dayStart,
          initialTab: CalendarDetailTab.habit,
        ),
      ),
      onAuthorExpense: () => showTdayAuthoringModal<void>(
        context: context,
        builder: (_) =>
            ManualExpenseAddDialog(store: store, initialDate: dayStart),
      ),
      onAuthorBlock: () => showTdayAuthoringModal<void>(
        context: context,
        builder: (_) => BlockEditorModal(
          store: store,
          clock: clock,
          selectedDayStart: dayStart,
          existing: null,
        ),
      ),
      onOpenQuickCapture: () => showTdayAuthoringModal<void>(
        context: context,
        builder: (_) => QuickCaptureSheet(
          initialDate: dayStart,
          store: store,
          onSaveNote: store.addQuickNote,
          onSaveRichNote: store.addQuickNote,
        ),
      ),
      onConvertQuickNote: store.convertQuickNoteToActivity,
      onSubmitQuickNote: (text) {
        final count = QuickCaptureParser.commitToStore(
          store,
          rawText: text,
          targetDate: dayStart,
        );
        showTdaySnackBar(
          context,
          message: count > 1
              ? '$count개 시간대 일과로 분할 저장했습니다.'
              : '"$text" 빠른 기록을 저장했습니다.',
        );
      },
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
                selectedDate: dayStart,
                isToday: isToday,
                onPrevDay: () =>
                    selectDate(dayStart.subtract(const Duration(days: 1))),
                onNextDay: () =>
                    selectDate(dayStart.add(const Duration(days: 1))),
                onPickDate: pickHomeDate,
                onResetToday: () =>
                    ref.read(homeSelectedDateProvider.notifier).resetToToday(),
                isConnected: store.appSettings.isLanConnected,
                pendingSyncCount: store.pendingQueueCount,
                onOpenSearch: () => context.push(TdayRoute.search),
                onOpenPairing: () => context.push(TdayRoute.pairing),
              ),
              if (isPcDesktop && width < 1024)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s16,
                  ),
                  child: PcMissingDiaryHomeCard(
                    todayLocal: todayStart,
                    selectedDate: dayStart,
                    compact: true,
                    onOpenSelectedDiary: openDiary,
                  ),
                ),
            ],
            if (store.sleepCandidatesForDate(dayStart).isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  width >= 1024 ? TdaySpace.s24 : TdaySpace.s16,
                  TdaySpace.s8,
                  width >= 1024 ? TdaySpace.s24 : TdaySpace.s16,
                  0,
                ),
                child: SleepSuggestionCard(
                  selectedDayStart: dayStart,
                  clock: clock,
                ),
              ),
            Expanded(
              child: TdayStateView(
                mode: mode,
                emptyTitle: '오늘 기록이 아직 없습니다',
                emptySubtitle: '첫 일과를 기록해\n오늘의 시간과 예산을 확인하세요.',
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
                        now: effectiveNow,
                        dayStart: dayStart,
                        todayStart: todayStart,
                        isToday: isToday,
                        isPcDesktop: isPcDesktop,
                        currentNowLocal: now,
                        todayBlocks: todayBlocks,
                        upcomingSummary: upcomingSummary,
                        quickAuthoringHub: quickAuthoringHub,
                        onOpenTimeline: openTimeline,
                        onOpenStats: openStats,
                        onOpenCalendar: openCalendar,
                        onOpenSubscriptions: openSubscriptions,
                        onOpenDiary: openDiary,
                      );
                    }
                    return _CompactHomeBody(
                      store: store,
                      now: effectiveNow,
                      dayStart: dayStart,
                      isToday: isToday,
                      currentNowLocal: now,
                      todayBlocks: todayBlocks,
                      upcomingSummary: upcomingSummary,
                      quickAuthoringHub: quickAuthoringHub,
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
      return !a.isDeleted && e.isAfter(dayStart) && s.isBefore(dayEnd);
    }).toList()..sort((a, b) => b.startUtc.compareTo(a.startUtc));
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.selectedDate,
    required this.isToday,
    required this.onPrevDay,
    required this.onNextDay,
    required this.onPickDate,
    required this.onResetToday,
    required this.isConnected,
    required this.pendingSyncCount,
    this.onOpenSearch,
    this.onOpenPairing,
  });

  final DateTime selectedDate;
  final bool isToday;
  final VoidCallback onPrevDay;
  final VoidCallback onNextDay;
  final VoidCallback onPickDate;
  final VoidCallback onResetToday;
  final bool isConnected;
  final int pendingSyncCount;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenPairing;

  @override
  Widget build(BuildContext context) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final weekday = weekdays[selectedDate.weekday - 1];
    final dateText = isToday
        ? '오늘, ${selectedDate.month}월 ${selectedDate.day}일 ($weekday)'
        : '${selectedDate.year}년 ${selectedDate.month}월 ${selectedDate.day}일 ($weekday)';

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final syncLabel = formatPcSyncStatusLabel(
      isConnected: isConnected,
      pendingCount: pendingSyncCount,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s16,
        vertical: TdaySpace.s8,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '이전 날',
            onPressed: onPrevDay,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: InkWell(
              key: const ValueKey('home_header_date_picker_button'),
              onTap: onPickDate,
              borderRadius: BorderRadius.circular(TdayRadius.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          dateText,
                          maxLines: 1,
                          softWrap: false,
                          style: Theme.of(context).textTheme.titleLarge?.tabular
                              .copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '다음 날',
            onPressed: onNextDay,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
          if (!isToday && !isCompact)
            TextButton(
              onPressed: onResetToday,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('오늘'),
            ),
          const SizedBox(width: TdaySpace.s4),
          InkWell(
            onTap: onOpenPairing,
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: TdaySyncStatusPill(
              isConnected: isConnected,
              label: syncLabel,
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
    required this.isToday,
    required this.currentNowLocal,
    required this.todayBlocks,
    required this.upcomingSummary,
    required this.quickAuthoringHub,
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
  final bool isToday;
  final DateTime currentNowLocal;
  final List<ActivityBlock> todayBlocks;
  final UpcomingBundleSummary upcomingSummary;
  final Widget quickAuthoringHub;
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
        quickAuthoringHub,
        const SizedBox(height: TdaySpace.s12),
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
          SizedBox(
            height: 380,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _TodayTimelineCard(
                    store: store,
                    blocks: todayBlocks,
                    isToday: isToday,
                    currentNowLocal: currentNowLocal,
                    expandHeight: true,
                    onOpenTimeline: onOpenTimeline,
                  ),
                ),
                const SizedBox(width: TdaySpace.s16),
                Expanded(
                  child: _UpcomingTodosCard(
                    store: store,
                    summary: upcomingSummary,
                    expandHeight: true,
                    onOpenCalendar: onOpenCalendar,
                  ),
                ),
              ],
            ),
          )
        else ...[
          _TodayTimelineCard(
            store: store,
            blocks: todayBlocks,
            isToday: isToday,
            currentNowLocal: currentNowLocal,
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
    required this.todayStart,
    required this.isToday,
    required this.isPcDesktop,
    required this.currentNowLocal,
    required this.todayBlocks,
    required this.upcomingSummary,
    required this.quickAuthoringHub,
    this.onOpenTimeline,
    this.onOpenStats,
    this.onOpenCalendar,
    this.onOpenSubscriptions,
    this.onOpenDiary,
  });

  final TdayStore store;
  final DateTime now;
  final DateTime dayStart;
  final DateTime todayStart;
  final bool isToday;
  final bool isPcDesktop;
  final DateTime currentNowLocal;
  final List<ActivityBlock> todayBlocks;
  final UpcomingBundleSummary upcomingSummary;
  final Widget quickAuthoringHub;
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
    final goalMinutes = store.appSettings.targetActiveMinutes.clamp(60, 1440);
    final goalLabel = '목표 ${formatDurationMinutes(goalMinutes)}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final fillViewport =
            constraints.maxHeight.isFinite && constraints.maxHeight >= 1040;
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
                  subtitleText: goalLabel,
                  progress: activeMinutes / goalMinutes,
                  ringColor: cs.secondary,
                  onTap: onOpenStats,
                ),
              ),
              const SizedBox(width: TdaySpace.s16),
              Expanded(
                flex: 4,
                child: isPcDesktop
                    ? PcMissingDiaryHomeCard(
                        todayLocal: todayStart,
                        selectedDate: dayStart,
                        onOpenSelectedDiary: onOpenDiary,
                      )
                    : DesktopHomeAiBriefingCard(
                        summary: _briefingText(
                          todayBlocks.length,
                          upcomingSummary,
                        ),
                        onOpenStats: onOpenStats,
                        onOpenDiary: null,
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
                isToday: isToday,
                currentNowLocal: currentNowLocal,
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
                quickAuthoringHub,
                const SizedBox(height: TdaySpace.s12),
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
              quickAuthoringHub,
              const SizedBox(height: TdaySpace.s16),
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
    final goalMinutes = store.appSettings.targetActiveMinutes.clamp(60, 1440);
    final goalLabel = '목표 ${formatDurationMinutes(goalMinutes)}';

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
            subtitleText: goalLabel,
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
    this.isToday = true,
    this.currentNowLocal,
    this.showHorizontalBar = false,
    this.isMobileStyled = false,
    this.expandHeight = false,
    this.onOpenTimeline,
  });

  final TdayStore store;
  final List<ActivityBlock> blocks;
  final DateTime? dayStart;
  final bool isToday;
  final DateTime? currentNowLocal;
  final bool showHorizontalBar;
  final bool isMobileStyled;
  final bool expandHeight;
  final ValueChanged<String?>? onOpenTimeline;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final nowLocal = currentNowLocal ?? DateTime.now();
    final rows = _buildTimelineRows(nowLocal);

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
            ] else
              const SizedBox(height: TdaySpace.s8),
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
                  child: ListView(primary: false, children: rows),
                ),
              )
            else
              _BoundedHomeScrollArea(
                itemCount: rows.length,
                estimatedItemHeight: 68,
                child: ListView(
                  primary: false,
                  shrinkWrap: rows.length <= 5,
                  physics: rows.length <= 5
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  children: rows,
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTimelineRows(DateTime nowLocal) {
    final widgets = <Widget>[];
    var insertedNowMarker = false;
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final startLocal = block.startUtc.toLocal();
      if (isToday && !insertedNowMarker && !startLocal.isAfter(nowLocal)) {
        widgets.add(_CurrentTimeFlowIndicator(nowLocal: nowLocal));
        insertedNowMarker = true;
      }
      widgets.add(
        _GoogleCalendarFlowRow(
          block: block,
          isLast: i == blocks.length - 1,
          category: store.categoriesById[block.categoryId],
          payments: store.payments
              .where((p) => p.activityBlockId == block.id)
              .toList(),
          onTap: () => onOpenTimeline?.call(block.id),
        ),
      );
    }
    if (isToday && !insertedNowMarker && blocks.isNotEmpty) {
      widgets.add(_CurrentTimeFlowIndicator(nowLocal: nowLocal));
    }
    return widgets;
  }
}

class _CurrentTimeFlowIndicator extends StatelessWidget {
  const _CurrentTimeFlowIndicator({required this.nowLocal});

  final DateTime nowLocal;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final hh = nowLocal.hour.toString().padLeft(2, '0');
    final mm = nowLocal.minute.toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              '$hh:$mm',
              style: tt.labelSmall?.tabular.copyWith(
                color: cs.error,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: cs.error, shape: BoxShape.circle),
          ),
          Expanded(
            child: Container(
              height: 1.5,
              color: cs.error.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoogleCalendarFlowRow extends StatelessWidget {
  const _GoogleCalendarFlowRow({
    required this.block,
    required this.isLast,
    required this.category,
    required this.payments,
    required this.onTap,
  });

  final ActivityBlock block;
  final bool isLast;
  final Category? category;
  final List<PaymentLog> payments;
  final VoidCallback onTap;

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final startLocal = block.startUtc.toLocal();
    final endLocal = block.endUtc.toLocal();

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 44,
            child: Padding(
              padding: const EdgeInsets.only(top: TdaySpace.s12),
              child: Text(
                _hhmm(startLocal),
                style: tt.labelSmall?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: TdaySpace.s12 + 4),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: cs.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 1.5, color: cs.outlineVariant),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: onTap,
              leading: TdayCategoryBadgeAvatar(
                tone: category?.tone ?? TdayTone.sky,
                iconName: category?.iconName ?? 'label',
                categoryName: category?.name,
                size: 36,
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      block.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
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
                        style: tt.labelSmall?.copyWith(
                          color: cs.onTertiaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
              subtitle: Text(
                block.crossesLocalMidnight
                    ? '${_hhmm(startLocal)}~익일 ${_hhmm(endLocal)}'
                    : '${_hhmm(startLocal)}~${_hhmm(endLocal)}',
                style: tt.bodySmall?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (block.photoPaths.isNotEmpty)
                    TdayAttachmentThumbnail(
                      paths: block.photoPaths,
                      photoCloudIds: block.photoCloudIds,
                      size: 36,
                    ),
                  if (block.photoPaths.isNotEmpty &&
                      payments
                              .where((p) => !p.isCancelled)
                              .fold<int>(
                                0,
                                (sum, p) => sum + p.effectiveAmount,
                              ) >
                          0)
                    const SizedBox(width: TdaySpace.s8),
                  _BlockExpenseText(payments: payments),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoundedHomeScrollArea extends StatelessWidget {
  const _BoundedHomeScrollArea({
    required this.itemCount,
    required this.estimatedItemHeight,
    required this.child,
  });

  final int itemCount;
  final double estimatedItemHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (itemCount <= 5) return child;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: estimatedItemHeight * 5),
      child: Scrollbar(child: child),
    );
  }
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
              _BoundedHomeScrollArea(
                itemCount: entries.length,
                estimatedItemHeight: 60,
                child: ListView.separated(
                  primary: false,
                  shrinkWrap: entries.length <= 5,
                  physics: entries.length <= 5
                      ? const NeverScrollableScrollPhysics()
                      : null,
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
              _BoundedHomeScrollArea(
                itemCount: notes.length,
                estimatedItemHeight: 44,
                child: SingleChildScrollView(
                  primary: false,
                  child: Wrap(
                    spacing: TdaySpace.s8,
                    runSpacing: TdaySpace.s8,
                    children: [
                      for (final note in notes)
                        InputChip(
                          label: Text(switch (note.amount) {
                            null => note.content,
                            final amount =>
                              '${note.content} · ${formatKrw(amount)}',
                          }),
                          onPressed: () =>
                              store.convertQuickNoteToActivity(note.id),
                          deleteIcon: const Icon(
                            Icons.payments_outlined,
                            size: 16,
                          ),
                          deleteButtonTooltipMessage: '지출로 전환',
                          onDeleted: () =>
                              store.convertQuickNoteToPayment(note.id),
                        ),
                    ],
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
