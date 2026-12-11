import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'timeline_widgets.dart';

/// `SCR-004` Timeline editor with minute-granular blocks, 1:N payments, and notification tray.
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({
    super.key,
    required this.store,
    this.clock = defaultClock,
    this.initialDate,
  });

  final TdayStore store;
  final Clock clock;
  final DateTime? initialDate;

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final dayBlocks = _blocksForSelectedDay();
        final unlinked = widget.store.payments
            .where((p) => p.activityBlockId == null)
            .toList();
        final isEmpty =
            widget.store.uiStateMode == UiStateMode.content && dayBlocks.isEmpty;
        final mode = isEmpty ? UiStateMode.empty : widget.store.uiStateMode;

        return Scaffold(
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => _shiftDay(-1),
                  tooltip: '이전 날',
                  icon: const Icon(Icons.chevron_left),
                ),
                Flexible(
                  child: Text(
                    _formatHeaderDate(_selectedDayStart),
                    style: Theme.of(context).textTheme.titleMedium?.tabular,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => _shiftDay(1),
                  tooltip: '다음 날',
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
            onRetry: () => widget.store.setUiStateMode(UiStateMode.content),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1024;
                final list = _TimelineBlockList(
                  store: widget.store,
                  blocks: dayBlocks,
                  selectedDayStart: _selectedDayStart,
                  onTapBlock: _openBlockEditor,
                  onLinkPayment: _linkPaymentToBlock,
                );
                if (!isWide) {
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
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: list),
                    const VerticalDivider(width: 1),
                    Expanded(
                      flex: 4,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(TdaySpace.s16),
                        child: NotificationLinkTray(
                          unlinkedPayments: unlinked,
                          onTapLink: (p) => _linkToFirstBlock(p, dayBlocks),
                          onAddManualPayment: _addManualPayment,
                        ),
                      ),
                    ),
                  ],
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
    return widget.store.activities.where((a) {
      final s = a.startUtc.toLocal();
      final e = a.endUtc.toLocal();
      return e.isAfter(_selectedDayStart) && s.isBefore(dayEnd);
    }).toList()
      ..sort((a, b) => a.startUtc.compareTo(b.startUtc));
  }

  void _linkPaymentToBlock(PaymentLog payment, ActivityBlock block) {
    widget.store.upsertPayment(payment.copyWith(activityBlockId: block.id));
  }

  void _linkToFirstBlock(PaymentLog payment, List<ActivityBlock> blocks) {
    if (blocks.isEmpty) return;
    _linkPaymentToBlock(payment, blocks.first);
  }

  void _addManualPayment() {
    final now = widget.clock().toUtc();
    widget.store.upsertPayment(
      PaymentLog(
        id: 'pay_manual_${now.millisecondsSinceEpoch}',
        merchant: '수동 입력 지출',
        amount: 5000,
        timestampUtc: now,
        categoryId: widget.store.categories.first.id,
      ),
    );
  }

  void _openMobileTray(
    List<PaymentLog> unlinked,
    List<ActivityBlock> dayBlocks,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: NotificationLinkTray(
          unlinkedPayments: unlinked,
          onTapLink: (p) {
            _linkToFirstBlock(p, dayBlocks);
            Navigator.of(context).pop();
          },
          onAddManualPayment: () {
            _addManualPayment();
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  void _openTemplateDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => RoutineTemplateDialog(
        onApplyTemplate: (name) {
          final now = widget.clock().toUtc();
          final start = DateTime(
            _selectedDayStart.year,
            _selectedDayStart.month,
            _selectedDayStart.day,
            9,
          ).toUtc();
          widget.store.upsertActivity(
            ActivityBlock(
              id: 'act_tpl_${now.millisecondsSinceEpoch}',
              title: name,
              startUtc: start,
              endUtc: start.add(const Duration(hours: 2)),
              categoryId: widget.store.categories.first.id,
              updatedAtUtc: now,
            ),
          );
        },
      ),
    );
  }

  void _openBlockEditor(ActivityBlock? existing) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _BlockEditorSheet(
        store: widget.store,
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
  });

  final TdayStore store;
  final List<ActivityBlock> blocks;
  final DateTime selectedDayStart;
  final ValueChanged<ActivityBlock> onTapBlock;
  final void Function(PaymentLog payment, ActivityBlock block) onLinkPayment;

  @override
  Widget build(BuildContext context) {
    final categories = store.categoriesById;
    return ListView.separated(
      padding: const EdgeInsets.all(TdaySpace.s16),
      itemCount: blocks.length,
      separatorBuilder: (_, _) => const SizedBox(height: TdaySpace.s8),
      itemBuilder: (context, index) {
        final block = blocks[index];
        return TimelineBlockCard(
          block: block,
          selectedDayStart: selectedDayStart,
          category: categories[block.categoryId],
          payments: store.payments
              .where((p) => p.activityBlockId == block.id)
              .toList(),
          onTap: () => onTapBlock(block),
          onAcceptPayment: (p) => onLinkPayment(p, block),
        );
      },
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
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s16,
        vertical: TdaySpace.s12,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '수집된 결제 알림 ($count건)',
              style: Theme.of(context).textTheme.titleSmall?.tabular,
            ),
          ),
          FilledButton.tonal(
            onPressed: onOpen,
            child: const Text('연결하기'),
          ),
        ],
      ),
    );
  }
}

class _BlockEditorSheet extends StatefulWidget {
  const _BlockEditorSheet({
    required this.store,
    required this.clock,
    required this.selectedDayStart,
    required this.existing,
  });

  final TdayStore store;
  final Clock clock;
  final DateTime selectedDayStart;
  final ActivityBlock? existing;

  @override
  State<_BlockEditorSheet> createState() => _BlockEditorSheetState();
}

class _BlockEditorSheetState extends State<_BlockEditorSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  late String _categoryId;
  bool _hasReceipt = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.existing?.title ?? '');
    _noteController = TextEditingController(text: widget.existing?.note ?? '');
    _categoryId =
        widget.existing?.categoryId ?? widget.store.categories.first.id;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _save() {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;
    final now = widget.clock().toUtc();
    final existing = widget.existing;
    final start =
        existing?.startUtc ??
        DateTime(
          widget.selectedDayStart.year,
          widget.selectedDayStart.month,
          widget.selectedDayStart.day,
          14,
        ).toUtc();
    final end = existing?.endUtc ?? start.add(const Duration(hours: 1));
    final note = _hasReceipt
        ? '${_noteController.text.trim()} [영수증 첨부]'.trim()
        : _noteController.text.trim();

    widget.store.upsertActivity(
      ActivityBlock(
        id: existing?.id ?? 'act_${now.millisecondsSinceEpoch}',
        title: title,
        startUtc: start,
        endUtc: end,
        categoryId: _categoryId,
        note: note,
        sourceVersion: existing == null
            ? SourceVersion.manual
            : SourceVersion.userEdited,
        updatedAtUtc: now,
      ),
    );
    Navigator.of(context).pop();
  }

  void _openHistory() {
    final existing = widget.existing;
    if (existing == null) return;
    final logs = widget.store.changeLogs
        .where((c) => c.entityId == existing.id)
        .toList();
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => ChangeLogSheet(
        logs: logs,
        onRevert: (logId) {
          widget.store.revertChangeLog(logId);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: TdaySpace.s24,
        right: TdaySpace.s24,
        top: TdaySpace.s24,
        bottom: MediaQuery.viewInsetsOf(context).bottom + TdaySpace.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.existing == null ? '새 일과 추가' : '일과 편집',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (widget.existing != null)
                TextButton(
                  onPressed: _openHistory,
                  child: const Text('변경 이력'),
                ),
            ],
          ),
          const SizedBox(height: TdaySpace.s12),
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(labelText: '일과 제목'),
          ),
          const SizedBox(height: TdaySpace.s12),
          TextField(
            controller: _noteController,
            maxLines: 2,
            decoration: const InputDecoration(labelText: '메모'),
          ),
          const SizedBox(height: TdaySpace.s8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('영수증 사진 첨부'),
            value: _hasReceipt,
            onChanged: (v) => setState(() => _hasReceipt = v),
          ),
          const SizedBox(height: TdaySpace.s16),
          FilledButton(onPressed: _save, child: const Text('저장')),
        ],
      ),
    );
  }
}
