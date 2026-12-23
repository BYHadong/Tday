import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../calendar/presentation/calendar_widgets.dart';
import '../../calendar/presentation/todo_authoring_modal.dart';
import '../../integrations/data/integration_settings.dart';
import '../../ledger/presentation/ledger_dialogs.dart';
import 'block_editor_modal.dart';
import 'timeline_authoring_hub.dart';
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

  Future<void> _pickHeaderDate() async {
    final picked = await showDatePicker(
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
            .where((p) => p.activityBlockId == null)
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
              TextButton.icon(
                onPressed: _openTemplateDialog,
                icon: const Icon(Icons.auto_fix_high, size: 18),
                label: const Text('템플릿'),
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
            emptySubtitle: '상단 + 버튼이나 템플릿으로 첫 일과를 추가해보세요.',
            onRetry: () =>
                ref.read(uiStateModeProvider.notifier).set(UiStateMode.content),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1024;
                final notes = _store.quickNotes
                    .where((n) => !n.isProcessed)
                    .toList();
                final hub = TimelineQuickAuthoringHubCard(
                  quickNotes: notes,
                  unlinkedCount: unlinked.length,
                  onAuthorTodo: () => _openTodoModal(CalendarDetailTab.todo),
                  onAuthorSchedule: () =>
                      _openTodoModal(CalendarDetailTab.schedule),
                  onAuthorHabit: () => _openTodoModal(CalendarDetailTab.habit),
                  onAuthorExpense: () => _addManualPayment(dayBlocks),
                  onAuthorBlock: () => _openBlockEditor(null),
                  onOpenQuickCapture: _openQuickCaptureModal,
                  onConvertQuickNote: _store.convertQuickNoteToActivity,
                  onSubmitQuickNote: (text) {
                    _store.addQuickNote(text);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('"$text" 빠른 기록을 저장했습니다.')),
                    );
                  },
                );
                if (!isWide) {
                  final list = _TimelineBlockList(
                    store: _store,
                    blocks: dayBlocks,
                    selectedDayStart: _selectedDayStart,
                    nowLocal: widget.clock().toLocal(),
                    headerHub: hub,
                    onTapBlock: _openBlockEditor,
                    onLinkPayment: _linkPaymentToBlock,
                    onEditPayment: _editPayment,
                    onDeletePayment: _deletePaymentWithUndo,
                  );
                  return Column(
                    children: [
                      Expanded(child: list),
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
                                const SizedBox(height: TdaySpace.s12),
                                OutlinedButton.icon(
                                  onPressed: () => _openBlockEditor(
                                    ActivityBlock(
                                      id: '',
                                      title: '',
                                      startUtc: _selectedDayStart
                                          .add(const Duration(hours: 15))
                                          .toUtc(),
                                      endUtc: _selectedDayStart
                                          .add(const Duration(hours: 16))
                                          .toUtc(),
                                      categoryId: _store.categories.first.id,
                                      updatedAtUtc: DateTime.now().toUtc(),
                                    ),
                                  ),
                                  icon: const Icon(Icons.add),
                                  label: const Text('빈 시간 — 탭하여 일과 추가'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: TdaySpace.s16),
                          Expanded(
                            flex: 4,
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(TdaySpace.s16),
                                child: NotificationLinkTray(
                                  unlinkedPayments: unlinked,
                                  onTapLink: (p) =>
                                      _linkToBlockWithPicker(p, dayBlocks),
                                  onAddManualPayment: () =>
                                      _addManualPayment(dayBlocks),
                                  onEditPayment: _editPayment,
                                  onDeletePayment: _deletePaymentWithUndo,
                                ),
                              ),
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
    return _store.activities.where((a) {
      final s = a.startUtc.toLocal();
      final e = a.endUtc.toLocal();
      return e.isAfter(_selectedDayStart) && s.isBefore(dayEnd);
    }).toList()..sort((a, b) => a.startUtc.compareTo(b.startUtc));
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

  void _deletePaymentWithUndo(PaymentLog payment) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    _store.deletePayment(payment.id);
    final latest = _store.changeLogs.isNotEmpty ? _store.changeLogs.last : null;
    if (latest != null) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text('${payment.merchant} 지출을 삭제했습니다.'),
          action: SnackBarAction(
            label: '되돌리기',
            onPressed: () => _store.revertChangeLog(latest.id),
          ),
        ),
      );
    }
  }

  void _openMobileTray(
    List<PaymentLog> unlinked,
    List<ActivityBlock> dayBlocks,
  ) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: NotificationLinkTray(
            unlinkedPayments: unlinked,
            onTapLink: (p) {
              Navigator.of(context).pop();
              _linkToBlockWithPicker(p, dayBlocks);
            },
            onAddManualPayment: () {
              Navigator.of(context).pop();
              _addManualPayment(dayBlocks);
            },
            onEditPayment: (p) {
              Navigator.of(context).pop();
              _editPayment(p);
            },
            onDeletePayment: (p) {
              Navigator.of(context).pop();
              _deletePaymentWithUndo(p);
            },
          ),
        ),
      ),
    );
  }

  void _openTemplateDialog() {
    final timeCats = _store.categories
        .where((c) => c.type != CategoryType.expense)
        .toList();
    final defaultCat = timeCats.isNotEmpty
        ? timeCats.first.id
        : _store.categories.first.id;
    showTdayAuthoringModal<void>(
      context: context,
      builder: (context) => RoutineTemplateDialog(
        templates: _store.routineTemplates,
        defaultCategoryId: defaultCat,
        categories: _store.categories,
        onApplyTemplate: (tpl) {
          final hasOverlap = tpl.blocks.isEmpty
              ? _store
                    .findOverlappingActivities(
                      _selectedDayStart
                          .add(Duration(minutes: tpl.preferredStartMinuteOfDay))
                          .toUtc(),
                      _selectedDayStart
                          .add(
                            Duration(
                              minutes:
                                  tpl.preferredStartMinuteOfDay +
                                  tpl.defaultDurationMinutes,
                            ),
                          )
                          .toUtc(),
                    )
                    .isNotEmpty
              : tpl.blocks.any((b) {
                  final start = _selectedDayStart
                      .add(Duration(minutes: b.startMinuteOfDay))
                      .toUtc();
                  final end = start.add(Duration(minutes: b.durationMinutes));
                  return _store
                      .findOverlappingActivities(start, end)
                      .isNotEmpty;
                });
          _store.applyRoutineTemplate(tpl.id, _selectedDayStart);
          if (hasOverlap && mounted) {
            ScaffoldMessenger.of(this.context).showSnackBar(
              const SnackBar(content: Text('루틴 적용 중 기존 일과와 시간이 겹치는 블록이 있습니다.')),
            );
          }
        },
        onCreateTemplate: (tpl) {
          _store.upsertRoutineTemplate(tpl);
        },
        onDeleteTemplate: (id) {
          _store.deleteRoutineTemplate(id);
        },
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
    required this.nowLocal,
    required this.headerHub,
    required this.onTapBlock,
    required this.onLinkPayment,
    required this.onEditPayment,
    required this.onDeletePayment,
  });

  final TdayStore store;
  final List<ActivityBlock> blocks;
  final DateTime selectedDayStart;
  final DateTime nowLocal;
  final Widget headerHub;
  final ValueChanged<ActivityBlock> onTapBlock;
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
        headerHub,
        const SizedBox(height: TdaySpace.s12),
        MobileTimeline3Card(
          blocks: blocks,
          payments: store.payments,
          nowLocal: nowLocal,
          onEditPayment: onEditPayment,
          onDeletePayment: onDeletePayment,
        ),
        const SizedBox(height: TdaySpace.s12),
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
        OutlinedButton.icon(
          onPressed: () => onTapBlock(
            ActivityBlock(
              id: '',
              title: '',
              startUtc: selectedDayStart.add(const Duration(hours: 15)).toUtc(),
              endUtc: selectedDayStart.add(const Duration(hours: 16)).toUtc(),
              categoryId: store.categories.first.id,
              updatedAtUtc: DateTime.now().toUtc(),
            ),
          ),
          icon: const Icon(Icons.add),
          label: const Text('빈 시간 — 탭하여 일과 추가'),
        ),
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
  late final TextEditingController _monthCtrl;
  late final TextEditingController _dayCtrl;
  late final TextEditingController _timeCtrl;
  late String _selectedCat;
  String? _selectedBlockId;

  @override
  void initState() {
    super.initState();
    _merchantCtrl = TextEditingController();
    _amountCtrl = TextEditingController(text: '5000');
    _monthCtrl = TextEditingController(
      text: widget.selectedDayStart.month.toString(),
    );
    _dayCtrl = TextEditingController(
      text: widget.selectedDayStart.day.toString(),
    );
    final nowLocal = widget.clock().toLocal();
    _timeCtrl = TextEditingController(
      text:
          '${nowLocal.hour.toString().padLeft(2, '0')}:${nowLocal.minute.toString().padLeft(2, '0')}',
    );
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
    _monthCtrl.dispose();
    _dayCtrl.dispose();
    _timeCtrl.dispose();
    super.dispose();
  }

  String? get _dateError => validateMonthDayInput(
    monthText: _monthCtrl.text,
    dayText: _dayCtrl.text,
    year: widget.selectedDayStart.year,
  );

  DateTime _parseTimestamp() {
    final parts = _timeCtrl.text.trim().split(':');
    final nowLocal = widget.clock().toLocal();
    final month = int.parse(_monthCtrl.text.trim());
    final day = int.parse(_dayCtrl.text.trim());
    final h = parts.length == 2
        ? (int.tryParse(parts[0]) ?? nowLocal.hour).clamp(0, 23)
        : nowLocal.hour;
    final m = parts.length == 2
        ? (int.tryParse(parts[1]) ?? nowLocal.minute).clamp(0, 59)
        : nowLocal.minute;
    return DateTime(widget.selectedDayStart.year, month, day, h, m).toUtc();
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
    if (_dateError != null) return;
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
      onSubmit: _dateError != null ? null : _saveManualPayment,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.storefront_outlined,
          title: '가맹점 및 금액',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _merchantCtrl,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '예: 스타벅스',
                ).copyWith(labelText: '가맹점'),
              ),
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        suffixText: '원',
                      ).copyWith(labelText: '금액 (원)'),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      controller: _monthCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        suffixText: '월',
                      ).copyWith(labelText: '월 (1~12)'),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      controller: _dayCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        suffixText: '일',
                      ).copyWith(labelText: '일 (1~31)'),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _timeCtrl,
                      decoration: TdayAuthoringInputDecoration.of(context)
                          .copyWith(labelText: '시각 (HH:mm)'),
                    ),
                  ),
                ],
              ),
              if (_dateError != null) ...[
                const SizedBox(height: TdaySpace.s8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: TdaySpace.s8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      Expanded(
                        child: Text(
                          _dateError!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onErrorContainer,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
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
              decoration: TdayAuthoringInputDecoration.of(context)
                  .copyWith(labelText: '연결 일과'),
              items: [
                const DropdownMenuItem(value: null, child: Text('연결 안 함')),
                for (final b in widget.dayBlocks)
                  DropdownMenuItem(value: b.id, child: Text(b.title)),
              ],
              onChanged: (v) => setState(() => _selectedBlockId = v),
            ),
          ),
      ],
    );
  }
}
