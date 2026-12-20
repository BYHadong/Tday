import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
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

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        final dayBlocks = _blocksForSelectedDay();
        final unlinked = _store.payments
            .where((p) => p.activityBlockId == null)
            .toList();
        final isEmpty =
            ref.watch(uiStateModeProvider) == UiStateMode.content &&
            dayBlocks.isEmpty;
        final mode = isEmpty
            ? UiStateMode.empty
            : ref.watch(uiStateModeProvider);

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
            onRetry: () =>
                ref.read(uiStateModeProvider.notifier).set(UiStateMode.content),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1024;
                final list = _TimelineBlockList(
                  store: _store,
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
                          onTapLink: (p) =>
                              _linkToBlockWithPicker(p, dayBlocks),
                          onAddManualPayment: () =>
                              _addManualPayment(dayBlocks),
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

  void _openMobileTray(
    List<PaymentLog> unlinked,
    List<ActivityBlock> dayBlocks,
  ) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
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

  void _openBlockEditor(ActivityBlock? existing) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (context) => _BlockEditorSheet(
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
        TdaySpace.listBottom,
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
            hasOverlap: store
                .findOverlappingActivities(block.startUtc, block.endUtc)
                .any((a) => a.id != block.id),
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
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s16,
        TdaySpace.s12,
        88,
        TdaySpace.s12,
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
          FilledButton.tonal(onPressed: onOpen, child: const Text('연결하기')),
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
    final startLocal =
        (existing?.startUtc ??
                widget.selectedDayStart.add(const Duration(hours: 14)))
            .toLocal();
    final endLocal =
        (existing?.endUtc ??
                widget.selectedDayStart.add(const Duration(hours: 15)))
            .toLocal();
    _startController = TextEditingController(text: _hhmm(startLocal));
    _endController = TextEditingController(text: _hhmm(endLocal));
    _endsNextDay = existing?.crossesLocalMidnight ?? false;
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense)
        .toList();
    _categoryId =
        existing?.categoryId ??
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
    return DateTime(
      base.year,
      base.month,
      base.day,
      h.clamp(0, 23),
      m.clamp(0, 59),
    );
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;
    final now = widget.clock().toUtc();
    final existing = widget.existing;
    final isNew = existing == null || existing.id.isEmpty;
    final start = _parseHhmm(
      _startController.text,
      widget.selectedDayStart,
    ).toUtc();
    var end = _parseHhmm(
      _endController.text,
      widget.selectedDayStart,
      nextDay: _endsNextDay,
    ).toUtc();
    if (!end.isAfter(start)) {
      end = start.add(const Duration(hours: 1));
    }
    final overlaps = widget.store
        .findOverlappingActivities(start, end)
        .where((a) => a.id != existing?.id)
        .toList();
    if (overlaps.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('시간 중복 경고'),
          content: Text('기존 일과(${overlaps.first.title})와 시간이 겹칩니다. 그래도 저장할까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('저장'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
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
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existing;
    if (existing == null || existing.id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('일과 삭제'),
        content: const Text('이 일과를 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    widget.store.deleteActivity(existing.id);
    final latest = widget.store.changeLogs.isNotEmpty
        ? widget.store.changeLogs.last
        : null;
    Navigator.of(context).pop();
    if (latest != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('${existing.title} 일과를 삭제했습니다.'),
          action: SnackBarAction(
            label: '되돌리기',
            onPressed: () => widget.store.revertChangeLog(latest.id),
          ),
        ),
      );
    }
  }

  void _openHistory() {
    final existing = widget.existing;
    if (existing == null) return;
    final logs = widget.store.changeLogs
        .where((c) => c.entityId == existing.id)
        .toList();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) => ChangeLogSheet(
        logs: logs,
        onRevert: (logId) {
          widget.store.revertChangeLog(logId);
        },
      ),
    );
  }

  Future<void> _pickTime(TextEditingController controller) async {
    final parsed = _parseHhmm(controller.text, widget.selectedDayStart);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parsed.hour, minute: parsed.minute),
    );
    if (picked == null || !mounted) return;
    setState(() {
      controller.text =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    });
  }

  void _applyDurationChip(String label) {
    final minutes = switch (label) {
      '+30분' => 30,
      '1시간' => 60,
      '1시간 30분' => 90,
      '2시간' => 120,
      _ => 60,
    };
    final startLocal = _parseHhmm(
      _startController.text,
      widget.selectedDayStart,
    );
    final endLocal = startLocal.add(Duration(minutes: minutes));
    final crossesMidnight =
        endLocal.day != startLocal.day ||
        endLocal.month != startLocal.month ||
        endLocal.year != startLocal.year;
    setState(() {
      _endController.text = _hhmm(endLocal);
      _endsNextDay = crossesMidnight;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense || c.id == _categoryId)
        .toList();
    final isEditing = widget.existing != null && widget.existing!.id.isNotEmpty;

    return TdayAuthoringShell(
      heroIcon: Icons.view_timeline_rounded,
      title: isEditing ? '일과 편집' : '새 일과 추가',
      headerTrailing: isEditing
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '일과 삭제',
                  onPressed: _confirmDelete,
                  icon: Icon(
                    Icons.delete_outline,
                    color: tday.authoringHeaderFg,
                  ),
                ),
                TextButton(
                  onPressed: _openHistory,
                  child: Text(
                    '변경 이력',
                    style: tt.labelLarge?.copyWith(
                      color: tday.authoringHeaderFg,
                    ),
                  ),
                ),
              ],
            )
          : null,
      onSubmit: _save,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리',
          child: TdayAuthoringCategoryPicker(
            categories: timeCats,
            selectedId: _categoryId,
            onSelected: (cat) => setState(() => _categoryId = cat.id),
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.edit_outlined,
          title: '일과 제목',
          child: TextField(
            controller: _titleController,
            decoration: TdayAuthoringInputDecoration.of(
              context,
              hintText: '예: 오전 집중 업무',
            ).copyWith(labelText: '일과 제목'),
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '시간',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _startController,
                      decoration: TdayAuthoringInputDecoration.of(context)
                          .copyWith(
                            labelText: '시작 (HH:mm)',
                            suffixIcon: IconButton(
                              tooltip: '시작 시간 선택',
                              icon: const Icon(Icons.access_time, size: 18),
                              onPressed: () => _pickTime(_startController),
                            ),
                          ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s8,
                    ),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: tday.authoringCardMutedFg,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _endController,
                      decoration: TdayAuthoringInputDecoration.of(context)
                          .copyWith(
                            labelText: '종료 (HH:mm)',
                            suffixIcon: IconButton(
                              tooltip: '종료 시간 선택',
                              icon: const Icon(Icons.access_time, size: 18),
                              onPressed: () => _pickTime(_endController),
                            ),
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s12),
              TdayAuthoringQuickChips(
                labels: const ['+30분', '1시간', '1시간 30분', '2시간'],
                onTap: _applyDurationChip,
              ),
              const SizedBox(height: TdaySpace.s8),
              Material(
                color: tday.authoringFieldBg,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                  ),
                  title: const Text('익일 종료 (자정 연결)'),
                  value: _endsNextDay,
                  onChanged: (v) => setState(() => _endsNextDay = v),
                ),
              ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.notes_outlined,
          title: '메모',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _noteController,
                maxLines: 2,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '일과 메모를 입력하세요',
                ).copyWith(labelText: '메모'),
              ),
              const SizedBox(height: TdaySpace.s8),
              Material(
                color: tday.authoringFieldBg,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                  ),
                  secondary: Icon(
                    Icons.receipt_long_outlined,
                    color: tday.authoringCardFg,
                  ),
                  title: const Text('영수증 사진 첨부'),
                  value: _hasReceipt,
                  onChanged: (v) => setState(() => _hasReceipt = v),
                ),
              ),
            ],
          ),
        ),
      ],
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
  late final TextEditingController _timeCtrl;
  late String _selectedCat;
  String? _selectedBlockId;

  @override
  void initState() {
    super.initState();
    _merchantCtrl = TextEditingController();
    _amountCtrl = TextEditingController(text: '5000');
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
    _timeCtrl.dispose();
    super.dispose();
  }

  DateTime _parseTimestamp() {
    final parts = _timeCtrl.text.trim().split(':');
    final nowLocal = widget.clock().toLocal();
    final h = parts.length == 2
        ? (int.tryParse(parts[0]) ?? nowLocal.hour).clamp(0, 23)
        : nowLocal.hour;
    final m = parts.length == 2
        ? (int.tryParse(parts[1]) ?? nowLocal.minute).clamp(0, 59)
        : nowLocal.minute;
    return DateTime(
      widget.selectedDayStart.year,
      widget.selectedDayStart.month,
      widget.selectedDayStart.day,
      h,
      m,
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
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '예: 스타벅스',
                ).copyWith(labelText: '가맹점'),
              ),
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  Expanded(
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
                      controller: _timeCtrl,
                      decoration: TdayAuthoringInputDecoration.of(context)
                          .copyWith(labelText: '결제 시각 (HH:mm)'),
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
