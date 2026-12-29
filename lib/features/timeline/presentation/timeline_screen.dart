import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/platform/llm_router.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../calendar/presentation/calendar_widgets.dart';
import '../../calendar/presentation/todo_authoring_modal.dart';
import '../../integrations/data/integration_settings.dart';
import '../../ledger/presentation/ledger_dialogs.dart';
import '../../pairing/presentation/watch_voice_pipeline_card.dart';
import '../../home/presentation/sleep_suggestion_card.dart';
import '../data/timeline_ai_generator.dart';
import 'block_editor_modal.dart';
import 'timeline_inline_authoring_card.dart';
import 'timeline_reactbits_views.dart';
import 'timeline_widgets.dart';

/// `SCR-004` Timeline editor with minute-granular blocks, 1:N payments, and notification tray.
class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({
    super.key,
    this.clock = defaultClock,
    this.initialDate,
  });
  final Clock clock;
  final DateTime? initialDate;

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  late DateTime _selectedDayStart;
  bool _newestFirst = true;

  bool get _isDesktopPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  @override
  void initState() {
    super.initState();
    final base = (widget.initialDate ?? widget.clock()).toLocal();
    _selectedDayStart = DateTime(base.year, base.month, base.day);
  }

  void _shiftDay(int delta) {
    setState(() {
      _selectedDayStart = _selectedDayStart.add(Duration(days: delta));
    });
  }

  Future<void> _runAiTimelineGeneration() async {
    await ref
        .read(timelineAiGeneratorProvider)
        .refreshLocalTelemetryForDate(
          store: _store,
          localDate: _selectedDayStart,
        );
    if (!mounted) return;
    final counts = TimelineAiGenerator.countSourcesForDate(
      store: _store,
      localDate: _selectedDayStart,
    );
    var includeDiary = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final cs = Theme.of(ctx).colorScheme;
          final tt = Theme.of(ctx).textTheme;
          return AlertDialog(
            title: const Text('AI 타임라인 자동 작성'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '음성 전사·기기 활동·방문 장소·결제 알림·메모를 바탕으로 AI 초안 일과를 자동 생성합니다. 직접 수정한 일과는 보존됩니다.',
                ),
                const SizedBox(height: TdaySpace.s12),
                Container(
                  key: const ValueKey('timeline_ai_source_summary'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(TdaySpace.s12),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                  ),
                  child: Text(
                    counts.toKoreanSummary(),
                    style: tt.labelMedium?.tabular.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: includeDiary,
                  title: const Text('일기도 함께 작성'),
                  subtitle: const Text('타임라인 생성 후 오늘의 일기도 자동 갱신'),
                  onChanged: (v) => setDlgState(() => includeDiary = v ?? true),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('취소'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: const Text('작성 시작'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;

    final progressNotifier = ValueNotifier<AiProcessProgress>(
      const AiProcessProgress(percent: 5, stageLabel: 'AI 타임라인 분석 준비 중...'),
    );
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => PopScope(
        canPop: false,
        child: Dialog(
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: ValueListenableBuilder<AiProcessProgress>(
              valueListenable: progressNotifier,
              builder: (_, progress, _) => TdayAiProgressCard(
                progress: progress,
                title: 'AI 타임라인 자동 작성',
              ),
            ),
          ),
        ),
      ),
    );

    TimelineAiGenerationResult? result;
    Object? error;
    try {
      result = await ref
          .read(timelineAiGeneratorProvider)
          .generateForDate(
            store: _store,
            localDate: _selectedDayStart,
            alsoGenerateDiary: includeDiary,
            onProgress: (p) {
              progressNotifier.value = p;
            },
          );
    } catch (e) {
      error = e;
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      progressNotifier.dispose();
    }

    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (error != null) {
      showTdayMessengerSnackBar(messenger, message: 'AI 타임라인 작성 실패: $error');
      return;
    }
    if (result == null) return;
    showTdayMessengerSnackBar(
      messenger,
      message: result.createdCount > 0
          ? 'AI 타임라인 ${result.createdCount}건 생성 (결제 연결 ${result.linkedPaymentCount}건 · ${result.engineLabel})'
          : '생성할 기록이 없거나 기존 수정 일과와 겹칩니다.',
    );
  }

  Future<void> _pickHeaderDate() async {
    final picked = await showTdayDatePicker(
      context: context,
      initialDate: _selectedDayStart,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDayStart = DateTime(picked.year, picked.month, picked.day);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        final dayBlocks = _blocksForSelectedDay();
        final unlinked = _store.payments
            .where(
              (p) =>
                  !p.isDeleted &&
                  p.activityBlockId == null &&
                  !p.skipActivityLink,
            )
            .toList();
        final mode = ref.watch(uiStateModeProvider);

        return Scaffold(
          appBar: AppBar(
            titleSpacing: TdaySpace.s8,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => _shiftDay(-1),
                  tooltip: '이전 날',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.chevron_left),
                ),
                Flexible(
                  child: InkWell(
                    key: const ValueKey('timeline_header_date_picker_button'),
                    onTap: _pickHeaderDate,
                    borderRadius: BorderRadius.circular(TdayRadius.sm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _formatHeaderDate(_selectedDayStart),
                                maxLines: 1,
                                softWrap: false,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.tabular
                                    .copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _shiftDay(1),
                  tooltip: '다음 날',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            actions: [
              if (canUseLlm(
                _store.llmConfig,
                isDesktopPlatform: _isDesktopPlatform,
              ))
                IconButton(
                  key: const ValueKey('timeline_ai_generate_button'),
                  onPressed: _runAiTimelineGeneration,
                  tooltip: 'AI 타임라인 자동 작성',
                  icon: const Icon(Icons.auto_awesome),
                ),
              TextButton.icon(
                key: const ValueKey('timeline_sort_toggle_mobile'),
                onPressed: () => setState(() => _newestFirst = !_newestFirst),
                icon: Icon(
                  _newestFirst ? Icons.south_rounded : Icons.north_rounded,
                  size: 16,
                ),
                label: Text(_newestFirst ? '최신순' : '시간순'),
              ),
              IconButton(
                onPressed: () => _openBlockEditor(null),
                tooltip: '일과 추가',
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          body: TdayStateView(
            mode: mode,
            emptyTitle: '이 날의 일과가 없습니다',
            emptySubtitle: '상단 + 버튼으로 첫 일과를 추가해보세요.',
            onRetry: () =>
                ref.read(uiStateModeProvider.notifier).set(UiStateMode.content),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1024;
                if (!isWide) {
                  final list = _TimelineBlockList(
                    store: _store,
                    blocks: dayBlocks,
                    selectedDayStart: _selectedDayStart,
                    onTapBlock: _openBlockEditor,
                    onLinkPayment: _linkPaymentToBlock,
                    onEditPayment: _editPayment,
                    onDeletePayment: _deletePaymentWithUndo,
                  );
                  return Column(
                    children: [
                      if (_store
                          .sleepCandidatesForDate(_selectedDayStart)
                          .isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            TdaySpace.s16,
                            TdaySpace.s12,
                            TdaySpace.s16,
                            0,
                          ),
                          child: SleepSuggestionCard(
                            selectedDayStart: _selectedDayStart,
                            clock: widget.clock,
                          ),
                        ),
                      Expanded(child: list),
                      if (unlinked.isNotEmpty)
                        _MobileTrayBar(
                          count: unlinked.length,
                          onOpen: () => _openMobileTray(unlinked, dayBlocks),
                        ),
                    ],
                  );
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    TdaySpace.s24,
                    TdaySpace.s24,
                    TdaySpace.s24,
                    TdaySpace.listBottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_store
                          .sleepCandidatesForDate(_selectedDayStart)
                          .isNotEmpty) ...[
                        SleepSuggestionCard(
                          selectedDayStart: _selectedDayStart,
                          clock: widget.clock,
                        ),
                        const SizedBox(height: TdaySpace.s16),
                      ],
                      DesktopTimeline2Card(
                        blocks: dayBlocks,
                        payments: _store.payments,
                        categoriesById: _store.categoriesById,
                        selectedDayStart: _selectedDayStart,
                        nowLocal: widget.clock().toLocal(),
                        hasOverlap: (block) => _store
                            .findOverlappingActivities(
                              block.startUtc,
                              block.endUtc,
                            )
                            .any((a) => a.id != block.id),
                        onTapBlock: _openBlockEditor,
                        onLinkPayment: _linkPaymentToBlock,
                        onAdjustEndMinutes: (block, delta) {
                          final nextEnd = block.endUtc.add(
                            Duration(minutes: delta),
                          );
                          if (!nextEnd.isAfter(block.startUtc)) return;
                          _store.upsertActivity(
                            block.copyWith(
                              endUtc: nextEnd,
                              sourceVersion: SourceVersion.userEdited,
                              updatedAtUtc: DateTime.now().toUtc(),
                            ),
                          );
                        },
                        onAddBlock: () => _openBlockEditor(null),
                        newestFirst: _newestFirst,
                        onToggleSort: () =>
                            setState(() => _newestFirst = !_newestFirst),
                        onEditPayment: _editPayment,
                        onDeletePayment: _deletePaymentWithUndo,
                      ),
                      const SizedBox(height: TdaySpace.s16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 6,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                DesktopInlineBlockAuthoringCard(
                                  store: _store,
                                  selectedDayStart: _selectedDayStart,
                                  onAuthorTodo: () =>
                                      _openTodoModal(CalendarDetailTab.todo),
                                  onAuthorSchedule: () => _openTodoModal(
                                    CalendarDetailTab.schedule,
                                  ),
                                  onAuthorHabit: () =>
                                      _openTodoModal(CalendarDetailTab.habit),
                                  onAuthorExpense: () =>
                                      _addManualPayment(dayBlocks),
                                  onOpenQuickCapture: _openQuickCaptureModal,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: TdaySpace.s16),
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      TdaySpace.s16,
                                    ),
                                    child: NotificationLinkTray(
                                      unlinkedPayments: unlinked,
                                      onTapLink: (p) =>
                                          _linkToBlockWithPicker(p, dayBlocks),
                                      onDismissLink:
                                          _dismissPaymentLinkWithUndo,
                                      onAddManualPayment: () =>
                                          _addManualPayment(dayBlocks),
                                      onEditPayment: _editPayment,
                                      onDeletePayment: _deletePaymentWithUndo,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: TdaySpace.s16),
                                const WatchVoicePipelineCard(compact: true),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  List<ActivityBlock> _blocksForSelectedDay() {
    final dayEnd = _selectedDayStart.add(const Duration(days: 1));
    final list = _store.activities.where((a) {
      final s = a.startUtc.toLocal();
      final e = a.endUtc.toLocal();
      return e.isAfter(_selectedDayStart) && s.isBefore(dayEnd);
    }).toList();
    list.sort(
      (a, b) => _newestFirst
          ? b.startUtc.compareTo(a.startUtc)
          : a.startUtc.compareTo(b.startUtc),
    );
    return list;
  }

  void _linkPaymentToBlock(PaymentLog payment, ActivityBlock block) {
    _store.upsertPayment(payment.copyWith(activityBlockId: block.id));
  }

  void _linkToBlockWithPicker(PaymentLog payment, List<ActivityBlock> blocks) {
    if (blocks.isEmpty) return;
    final matching = blocks.firstWhere(
      (b) =>
          !payment.timestampUtc.isBefore(b.startUtc) &&
          !payment.timestampUtc.isAfter(b.endUtc),
      orElse: () => blocks.first,
    );
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${payment.merchant} 연결할 일과 선택'),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final b in blocks)
                  ListTile(
                    title: Text(b.title),
                    subtitle: Text(b.id == matching.id ? '시간 일치 추천' : b.note),
                    selected: b.id == matching.id,
                    onTap: () {
                      _linkPaymentToBlock(payment, b);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('취소'),
          ),
        ],
      ),
    );
  }

  void _addManualPayment(List<ActivityBlock> dayBlocks) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (ctx) => _ManualPaymentDialog(
        store: _store,
        clock: widget.clock,
        selectedDayStart: _selectedDayStart,
        dayBlocks: dayBlocks,
      ),
    );
  }

  void _editPayment(PaymentLog payment) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => PaymentEditDialog(store: _store, payment: payment),
    );
  }

  void _dismissPaymentLinkWithUndo(PaymentLog payment) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    _store.dismissPaymentLink(payment.id);
    showTdayMessengerSnackBar(
      messenger,
      message: '${payment.merchant} 알림을 목록에서 숨겼습니다.',
      action: SnackBarAction(
        label: '되돌리기',
        onPressed: () => _store.restorePaymentLinkDismiss(payment.id),
      ),
    );
  }

  void _deletePaymentWithUndo(PaymentLog payment) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    _store.deletePayment(payment.id);
    showTdayMessengerSnackBar(
      messenger,
      message: '${payment.merchant} 지출을 삭제했습니다.',
      action: SnackBarAction(
        label: '되돌리기',
        onPressed: () => _store.restorePayment(payment.id),
      ),
    );
  }

  void _openMobileTray(
    List<PaymentLog> unlinked,
    List<ActivityBlock> dayBlocks,
  ) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
            ),
            child: SingleChildScrollView(
              child: NotificationLinkTray(
                unlinkedPayments: unlinked,
                onTapLink: (p) {
                  Navigator.of(sheetContext).pop();
                  _linkToBlockWithPicker(p, dayBlocks);
                },
                onDismissLink: (p) {
                  Navigator.of(sheetContext).pop();
                  _dismissPaymentLinkWithUndo(p);
                },
                onAddManualPayment: () {
                  Navigator.of(sheetContext).pop();
                  _addManualPayment(dayBlocks);
                },
                onEditPayment: (p) {
                  Navigator.of(sheetContext).pop();
                  _editPayment(p);
                },
                onDeletePayment: (p) {
                  Navigator.of(sheetContext).pop();
                  _deletePaymentWithUndo(p);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openTodoModal(CalendarDetailTab tab) async {
    final result = await showTdayAuthoringModal<TodoAuthoringResult>(
      context: context,
      builder: (_) => TodoAuthoringModal(
        store: _store,
        initialDate: _selectedDayStart,
        initialTab: tab,
      ),
    );
    if (result == null || !mounted) return;
    final settings = ref.read(integrationSettingsProvider);
    final sync = ref.read(googleSyncControllerProvider.notifier);
    if (result.movedFromRemote != null && settings.googleCalendarEnabled) {
      await sync.pushDelete(result.movedFromRemote!, enabled: true);
    }
    final enabled = switch (result.item.type) {
      TodoType.schedule => settings.googleCalendarEnabled,
      TodoType.todo => settings.googleTasksEnabled,
      TodoType.habit => false,
    };
    if (!enabled) return;
    if (result.action == 'delete') {
      await sync.pushDelete(result.item, enabled: true);
    } else if (result.item.type == TodoType.schedule &&
        result.item.externalCalendarId == null) {
      return;
    } else {
      await sync.pushCreateOrUpdate(result.item, enabled: true);
    }
  }

  void _openQuickCaptureModal() {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => QuickCaptureSheet(
        initialDate: _selectedDayStart,
        store: _store,
        onSaveNote: _store.addQuickNote,
        onSaveRichNote: _store.addQuickNote,
      ),
    );
  }

  void _openBlockEditor(ActivityBlock? existing) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (context) => BlockEditorModal(
        store: _store,
        clock: widget.clock,
        selectedDayStart: _selectedDayStart,
        existing: existing,
      ),
    );
  }

  String _formatHeaderDate(DateTime d) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return '${d.month}월 ${d.day}일 (${weekdays[d.weekday - 1]})';
  }
}

class _TimelineBlockList extends StatelessWidget {
  const _TimelineBlockList({
    required this.store,
    required this.blocks,
    required this.selectedDayStart,
    required this.onTapBlock,
    required this.onLinkPayment,
    required this.onEditPayment,
    required this.onDeletePayment,
  });

  final TdayStore store;
  final List<ActivityBlock> blocks;
  final DateTime selectedDayStart;
  final ValueChanged<ActivityBlock?> onTapBlock;
  final void Function(PaymentLog payment, ActivityBlock block) onLinkPayment;
  final ValueChanged<PaymentLog> onEditPayment;
  final ValueChanged<PaymentLog> onDeletePayment;

  @override
  Widget build(BuildContext context) {
    final categories = store.categoriesById;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.listBottom,
      ),
      children: [
        if (blocks.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: TdaySpace.s12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(TdaySpace.s16),
                child: Text(
                  '이 날의 일과가 없습니다',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        for (final block in blocks) ...[
          TimelineBlockCard(
            block: block,
            selectedDayStart: selectedDayStart,
            category: categories[block.categoryId],
            payments: store.payments
                .where((p) => p.activityBlockId == block.id)
                .toList(),
            hasOverlap: store
                .findOverlappingActivities(block.startUtc, block.endUtc)
                .any((a) => a.id != block.id),
            onTap: () => onTapBlock(block),
            onAcceptPayment: (p) => onLinkPayment(p, block),
            onEditPayment: onEditPayment,
            onDeletePayment: onDeletePayment,
            onAdjustEndMinutes: (delta) {
              final nextEnd = block.endUtc.add(Duration(minutes: delta));
              if (!nextEnd.isAfter(block.startUtc)) return;
              store.upsertActivity(
                block.copyWith(
                  endUtc: nextEnd,
                  sourceVersion: SourceVersion.userEdited,
                  updatedAtUtc: DateTime.now().toUtc(),
                ),
              );
            },
          ),
          const SizedBox(height: TdaySpace.s8),
        ],
      ],
    );
  }
}

class _MobileTrayBar extends StatelessWidget {
  const _MobileTrayBar({required this.count, required this.onOpen});

  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s16,
            vertical: TdaySpace.s12,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '수집된 결제 알림 ($count건)',
                  style: Theme.of(context).textTheme.titleSmall?.tabular,
                ),
              ),
              FilledButton.tonal(onPressed: onOpen, child: const Text('연결하기')),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManualPaymentDialog extends StatefulWidget {
  const _ManualPaymentDialog({
    required this.store,
    required this.clock,
    required this.selectedDayStart,
    required this.dayBlocks,
  });

  final TdayStore store;
  final Clock clock;
  final DateTime selectedDayStart;
  final List<ActivityBlock> dayBlocks;

  @override
  State<_ManualPaymentDialog> createState() => _ManualPaymentDialogState();
}

class _ManualPaymentDialogState extends State<_ManualPaymentDialog> {
  late final TextEditingController _merchantCtrl;
  late final TextEditingController _amountCtrl;
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  late String _selectedCat;
  String? _selectedBlockId;

  @override
  void initState() {
    super.initState();
    _merchantCtrl = TextEditingController();
    _amountCtrl = TextEditingController(text: '5000');
    _selectedDate = DateTime(
      widget.selectedDayStart.year,
      widget.selectedDayStart.month,
      widget.selectedDayStart.day,
    );
    final nowLocal = widget.clock().toLocal();
    final flooredMin = (nowLocal.minute ~/ 15) * 15;
    _selectedTime = TimeOfDay(hour: nowLocal.hour, minute: flooredMin);
    final expenseCats = widget.store.categories
        .where((c) => c.type != CategoryType.time)
        .toList();
    _selectedCat = expenseCats.isNotEmpty
        ? expenseCats.first.id
        : widget.store.categories.first.id;
    _selectedBlockId = widget.dayBlocks.isNotEmpty
        ? widget.dayBlocks.first.id
        : null;
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  DateTime _parseTimestamp() {
    return DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    ).toUtc();
  }

  void _addAmountChip(String label) {
    final delta = switch (label) {
      '+1천' => 1000,
      '+5천' => 5000,
      '+1만' => 10000,
      '+5만' => 50000,
      _ => 0,
    };
    final current = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    setState(() {
      _amountCtrl.text = '${current + delta}';
    });
  }

  void _saveManualPayment() {
    final merchant = _merchantCtrl.text.trim();
    final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (merchant.isEmpty || amount <= 0) return;
    final tsUtc = _parseTimestamp();
    widget.store.upsertPayment(
      PaymentLog(
        id: 'pay_manual_${tsUtc.millisecondsSinceEpoch}',
        merchant: merchant,
        amount: amount,
        timestampUtc: tsUtc,
        categoryId: _selectedCat,
        activityBlockId: _selectedBlockId,
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final expenseCats = widget.store.categories
        .where((c) => c.type != CategoryType.time)
        .toList();

    return TdayAuthoringShell(
      heroIcon: Icons.receipt_long_rounded,
      title: '수동 지출 추가',
      onSubmit: _saveManualPayment,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.storefront_outlined,
          title: '가맹점 및 금액',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _merchantCtrl,
                maxLength: 80,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '예: 스타벅스',
                ).copyWith(labelText: '가맹점'),
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  suffixText: '원',
                ).copyWith(labelText: '금액 (원)'),
              ),
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  Expanded(
                    child: TdayDatePickerField(
                      label: '날짜',
                      date: _selectedDate,
                      onChanged: (d) => setState(() => _selectedDate = d),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TdayTimePickerField(
                      label: '시각',
                      time: _selectedTime,
                      title: '지출 시각',
                      onChanged: (t) => setState(() => _selectedTime = t),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: const ['+1천', '+5천', '+1만', '+5만'],
                onTap: _addAmountChip,
              ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리',
          child: TdayAuthoringCategoryPicker(
            categories: expenseCats,
            selectedId: _selectedCat,
            onSelected: (cat) => setState(() => _selectedCat = cat.id),
          ),
        ),
        if (widget.dayBlocks.isNotEmpty)
          TdayAuthoringSectionCard(
            icon: Icons.link_outlined,
            title: '연결 일과',
            child: DropdownButtonFormField<String?>(
              initialValue: _selectedBlockId,
              isExpanded: true,
              decoration: TdayAuthoringInputDecoration.of(context)
                  .copyWith(labelText: '연결 일과'),
              selectedItemBuilder: (context) => [
                const Text(
                  '연결 안 함',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                for (final b in widget.dayBlocks)
                  Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text(
                    '연결 안 함',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                for (final b in widget.dayBlocks)
                  DropdownMenuItem(
                    value: b.id,
                    child: Text(
                      b.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _selectedBlockId = v),
            ),
          ),
      ],
    );
  }
}
