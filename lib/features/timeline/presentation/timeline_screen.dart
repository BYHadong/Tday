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
                          onTapLink: (p) => _linkToBlockWithPicker(p, dayBlocks),
                          onAddManualPayment: () => _addManualPayment(dayBlocks),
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
                    subtitle: Text(
                      b.id == matching.id ? '시간 일치 추천' : b.note,
                    ),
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
    final merchantCtrl = TextEditingController();
    final amountCtrl = TextEditingController(text: '5000');
    final expenseCats = widget.store.categories
        .where((c) => c.type != CategoryType.time)
        .toList();
    var selectedCat = expenseCats.isNotEmpty
        ? expenseCats.first.id
        : widget.store.categories.first.id;
    String? selectedBlockId = dayBlocks.isNotEmpty ? dayBlocks.first.id : null;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('수동 지출 추가'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: merchantCtrl,
                  decoration: const InputDecoration(labelText: '가맹점'),
                ),
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '금액 (원)'),
                ),
                const SizedBox(height: TdaySpace.s8),
                DropdownButtonFormField<String>(
                  initialValue: selectedCat,
                  decoration: const InputDecoration(labelText: '카테고리'),
                  items: [
                    for (final c in expenseCats)
                      DropdownMenuItem(value: c.id, child: Text(c.name)),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedCat = v);
                  },
                ),
                if (dayBlocks.isNotEmpty) ...[
                  const SizedBox(height: TdaySpace.s8),
                  DropdownButtonFormField<String?>(
                    initialValue: selectedBlockId,
                    decoration: const InputDecoration(labelText: '연결 일과'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('연결 안 함')),
                      for (final b in dayBlocks)
                        DropdownMenuItem(value: b.id, child: Text(b.title)),
                    ],
                    onChanged: (v) => setDialogState(() => selectedBlockId = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () {
                final merchant = merchantCtrl.text.trim();
                final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
                if (merchant.isEmpty || amount <= 0) return;
                final now = widget.clock().toUtc();
                widget.store.upsertPayment(
                  PaymentLog(
                    id: 'pay_manual_${now.millisecondsSinceEpoch}',
                    merchant: merchant,
                    amount: amount,
                    timestampUtc: now,
                    categoryId: selectedCat,
                    activityBlockId: selectedBlockId,
                  ),
                );
                Navigator.of(ctx).pop();
              },
              child: const Text('저장'),
            ),
          ],
        ),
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
            Navigator.of(context).pop();
            _linkToBlockWithPicker(p, dayBlocks);
          },
          onAddManualPayment: () {
            Navigator.of(context).pop();
            _addManualPayment(dayBlocks);
          },
        ),
      ),
    );
  }

  void _openTemplateDialog() {
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense)
        .toList();
    final defaultCat = timeCats.isNotEmpty
        ? timeCats.first.id
        : widget.store.categories.first.id;
    showDialog<void>(
      context: context,
      builder: (context) => RoutineTemplateDialog(
        templates: widget.store.routineTemplates,
        defaultCategoryId: defaultCat,
        onApplyTemplate: (tpl) {
          widget.store.applyRoutineTemplate(tpl.id, _selectedDayStart);
        },
        onCreateTemplate: (tpl) {
          widget.store.upsertRoutineTemplate(tpl);
        },
        onDeleteTemplate: (id) {
          widget.store.deleteRoutineTemplate(id);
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
    final notes = store.quickNotes.where((n) => !n.isProcessed).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.s16,
        96,
      ),
      children: [
        if (notes.isNotEmpty) ...[
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            children: [
              for (final note in notes.take(4))
                ActionChip(
                  avatar: const Icon(Icons.bolt, size: 16),
                  label: Text(note.content),
                  onPressed: () => store.convertQuickNoteToActivity(note.id),
                ),
            ],
          ),
          const SizedBox(height: TdaySpace.s12),
        ],
        for (final block in blocks) ...[
          TimelineBlockCard(
            block: block,
            selectedDayStart: selectedDayStart,
            category: categories[block.categoryId],
            payments: store.payments
                .where((p) => p.activityBlockId == block.id)
                .toList(),
            onTap: () => onTapBlock(block),
            onAcceptPayment: (p) => onLinkPayment(p, block),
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
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  late String _categoryId;
  bool _hasReceipt = false;
  bool _endsNextDay = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleController = TextEditingController(text: existing?.title ?? '');
    _noteController = TextEditingController(text: existing?.note ?? '');
    final startLocal = (existing?.startUtc ??
            widget.selectedDayStart.add(const Duration(hours: 14)))
        .toLocal();
    final endLocal = (existing?.endUtc ??
            widget.selectedDayStart.add(const Duration(hours: 15)))
        .toLocal();
    _startController = TextEditingController(text: _hhmm(startLocal));
    _endController = TextEditingController(text: _hhmm(endLocal));
    _endsNextDay = existing?.crossesMidnight ?? false;
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense)
        .toList();
    _categoryId = existing?.categoryId ??
        (timeCats.isNotEmpty
            ? timeCats.first.id
            : widget.store.categories.first.id);
  }

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  DateTime _parseHhmm(String text, DateTime dayBase, {bool nextDay = false}) {
    final parts = text.split(':');
    final h = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 14) : 14;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    final base = nextDay ? dayBase.add(const Duration(days: 1)) : dayBase;
    return DateTime(base.year, base.month, base.day, h.clamp(0, 23), m.clamp(0, 59));
  }

  void _save() {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;
    final now = widget.clock().toUtc();
    final existing = widget.existing;
    final isNew = existing == null || existing.id.isEmpty;
    final start = _parseHhmm(_startController.text, widget.selectedDayStart).toUtc();
    var end = _parseHhmm(
      _endController.text,
      widget.selectedDayStart,
      nextDay: _endsNextDay,
    ).toUtc();
    if (!end.isAfter(start)) {
      end = start.add(const Duration(hours: 1));
    }
    final note = _hasReceipt
        ? '${_noteController.text.trim()} [영수증 첨부]'.trim()
        : _noteController.text.trim();

    widget.store.upsertActivity(
      ActivityBlock(
        id: isNew ? 'act_${now.millisecondsSinceEpoch}' : existing.id,
        title: title,
        startUtc: start,
        endUtc: end,
        categoryId: _categoryId,
        note: note,
        sourceVersion: isNew ? SourceVersion.manual : SourceVersion.userEdited,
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
              if (widget.existing != null && widget.existing!.id.isNotEmpty) ...[
                IconButton(
                  tooltip: '일과 삭제',
                  onPressed: () {
                    widget.store.deleteActivity(widget.existing!.id);
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.delete_outline),
                ),
                TextButton(
                  onPressed: _openHistory,
                  child: const Text('변경 이력'),
                ),
              ],
            ],
          ),
          const SizedBox(height: TdaySpace.s12),
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(labelText: '일과 제목'),
          ),
          const SizedBox(height: TdaySpace.s8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _startController,
                  decoration: const InputDecoration(labelText: '시작 (HH:mm)'),
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: TextField(
                  controller: _endController,
                  decoration: const InputDecoration(labelText: '종료 (HH:mm)'),
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('익일 종료 (자정 연결)'),
            value: _endsNextDay,
            onChanged: (v) => setState(() => _endsNextDay = v),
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
