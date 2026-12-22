import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// `MODAL-03` Soft Glass + Aurora ActivityBlock create/edit/delete modal.
class BlockEditorModal extends StatefulWidget {
  const BlockEditorModal({
    super.key,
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
  State<BlockEditorModal> createState() => _BlockEditorModalState();
}

class _BlockEditorModalState extends State<BlockEditorModal> {
  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  late String _categoryId;
  bool _hasReceipt = false;
  bool _endsNextDay = false;
  int _focusLevel = 4; // 1..5 -> 20%..100%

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

  int _computedDurationMinutes() {
    final start = _parseHhmm(_startController.text, widget.selectedDayStart);
    var end = _parseHhmm(
      _endController.text,
      widget.selectedDayStart,
      nextDay: _endsNextDay,
    );
    if (!end.isAfter(start)) {
      end = start.add(const Duration(hours: 1));
    }
    return end.difference(start).inMinutes;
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense || c.id == _categoryId)
        .toList();
    final existing = widget.existing;
    final isEditing = existing != null && existing.id.isNotEmpty;
    final linkedPayments = isEditing
        ? widget.store.payments
              .where((p) => p.activityBlockId == existing.id)
              .toList()
        : const <PaymentLog>[];
    final durationMinutes = _computedDurationMinutes();

    return TdayAuthoringShell(
      heroIcon: Icons.schedule_rounded,
      title: isEditing ? '일과 블록 수정 · 삭제' : '새 일과 추가',
      subtitle: '시간 구간, 활동 카테고리·몰입도 및 연결된 지출을 편집하거나 삭제합니다',
      leadingFooterAction: isEditing
          ? TdayAuthoringDestructiveButton(
              label: '블록 삭제',
              tooltip: '일과 삭제',
              onPressed: _confirmDelete,
            )
          : null,
      submitLabel: isEditing ? '변경 저장' : '저장',
      onSubmit: _save,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '시간 구간 & 활동 제목',
          badgeText: '✨ 타임라인 편집',
          trailing: isEditing
              ? TextButton(onPressed: _openHistory, child: const Text('변경 이력'))
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _TimeSummaryBox(
                      label: '시작 시각',
                      value: _startController.text,
                      onTap: () => _pickTime(_startController),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: _TimeSummaryBox(
                      label: '종료 시각',
                      value: _endController.text,
                      onTap: () => _pickTime(_endController),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TdaySpace.s12,
                        vertical: TdaySpace.s8,
                      ),
                      decoration: BoxDecoration(
                        color: tday.mint.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tday.success.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '총 소요 시간',
                            style: tt.labelSmall?.copyWith(
                              color: tday.authoringCardMutedFg,
                            ),
                          ),
                          Text(
                            formatDurationMinutes(durationMinutes),
                            style: tt.labelLarge?.tabular.copyWith(
                              color: tday.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: const ['+30분', '1시간', '1시간 30분', '2시간'],
                onTap: _applyDurationChip,
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: _titleController,
                decoration:
                    TdayAuthoringInputDecoration.of(
                      context,
                      hintText: '예: 오전 집중 업무',
                    ).copyWith(
                      labelText: '일과 제목',
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: cs.primary, width: 1.25),
                      ),
                    ),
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
          icon: Icons.category_outlined,
          title: '카테고리',
          badgeText: '집중 몰입도',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdayAuthoringCategoryPicker(
                categories: timeCats,
                selectedId: _categoryId,
                onSelected: (cat) => setState(() => _categoryId = cat.id),
              ),
              const SizedBox(height: TdaySpace.s12),
              _FocusImmersionBar(
                level: _focusLevel,
                onChanged: (v) => setState(() => _focusLevel = v),
              ),
              const SizedBox(height: TdaySpace.s12),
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
        if (isEditing && linkedPayments.isNotEmpty)
          TdayAuthoringSectionCard(
            icon: Icons.receipt_long_outlined,
            title: '연결된 지출 내역 (${linkedPayments.length}건)',
            badgeText: '자동 시간 매칭됨',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < linkedPayments.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s8),
                  _LinkedPaymentCard(
                    payment: linkedPayments[i],
                    onUnlink: () {
                      widget.store.upsertPayment(
                        linkedPayments[i].copyWith(clearActivityBlockId: true),
                      );
                      setState(() {});
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _TimeSummaryBox extends StatelessWidget {
  const _TimeSummaryBox({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s12,
          vertical: TdaySpace.s8,
        ),
        decoration: BoxDecoration(
          color: tday.authoringAccentBg.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tday.luminousBorder.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: tt.labelSmall?.copyWith(color: tday.authoringCardMutedFg),
            ),
            Text(
              value,
              style: tt.labelLarge?.tabular.copyWith(
                color: tday.authoringCardFg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FocusImmersionBar extends StatelessWidget {
  const _FocusImmersionBar({required this.level, required this.onChanged});

  final int level;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final pct = level * 20;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s12,
        vertical: TdaySpace.s8,
      ),
      decoration: BoxDecoration(
        color: tday.authoringFieldBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tday.authoringCardBorder),
      ),
      child: Wrap(
        spacing: TdaySpace.s8,
        runSpacing: TdaySpace.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '집중 몰입도',
            style: tt.labelSmall?.copyWith(color: tday.authoringCardMutedFg),
          ),
          for (var step = 1; step <= 5; step++)
            InkWell(
              onTap: () => onChanged(step),
              borderRadius: BorderRadius.circular(TdayRadius.full),
              child: Container(
                width: 24,
                height: 10,
                decoration: BoxDecoration(
                  color: step <= level
                      ? (step <= 2
                            ? tday.heroGradientStart
                            : tday.heroGradientMid)
                      : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(TdayRadius.full),
                ),
              ),
            ),
          Text(
            '$pct% · ${level >= 4 ? '고집중' : '여유'}',
            style: tt.labelSmall?.tabular.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkedPaymentCard extends StatelessWidget {
  const _LinkedPaymentCard({required this.payment, required this.onUnlink});

  final PaymentLog payment;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: tday.mint.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: cs.secondary.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: tday.heroGradientMid),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: TdaySpace.s8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            payment.merchant,
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatKrw(payment.amount),
                            style: tt.labelMedium?.tabular.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(76, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s12,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: onUnlink,
                      child: const Text('연결 해제'),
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
