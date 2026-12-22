import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// Desktop (`>= 1024`) inline card-based block authoring panel (`77:1057` in Figma `58:2632`).
class DesktopInlineBlockAuthoringCard extends StatefulWidget {
  const DesktopInlineBlockAuthoringCard({
    super.key,
    required this.store,
    required this.selectedDayStart,
    required this.onAuthorTodo,
    required this.onAuthorSchedule,
    required this.onAuthorHabit,
    required this.onAuthorExpense,
    required this.onOpenQuickCapture,
  });

  final TdayStore store;
  final DateTime selectedDayStart;
  final VoidCallback onAuthorTodo;
  final VoidCallback onAuthorSchedule;
  final VoidCallback onAuthorHabit;
  final VoidCallback onAuthorExpense;
  final VoidCallback onOpenQuickCapture;

  @override
  State<DesktopInlineBlockAuthoringCard> createState() =>
      _DesktopInlineBlockAuthoringCardState();
}

class _DesktopInlineBlockAuthoringCardState
    extends State<DesktopInlineBlockAuthoringCard> {
  final _titleController = TextEditingController();
  late String _selectedCategoryId;
  TimeOfDay _startTime = const TimeOfDay(hour: 19, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 20, minute: 30);

  @override
  void initState() {
    super.initState();
    _selectedCategoryId = widget.store.categories.isNotEmpty
        ? widget.store.categories.first.id
        : '';
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _pickTime({required bool isStart}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startTime = picked;
      } else {
        _endTime = picked;
      }
    });
  }

  void _saveBlock() {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('활동 제목을 입력해 주세요.')));
      return;
    }
    final startLocal = DateTime(
      widget.selectedDayStart.year,
      widget.selectedDayStart.month,
      widget.selectedDayStart.day,
      _startTime.hour,
      _startTime.minute,
    );
    var endLocal = DateTime(
      widget.selectedDayStart.year,
      widget.selectedDayStart.month,
      widget.selectedDayStart.day,
      _endTime.hour,
      _endTime.minute,
    );
    if (!endLocal.isAfter(startLocal)) {
      endLocal = endLocal.add(const Duration(days: 1));
    }
    widget.store.upsertActivity(
      ActivityBlock(
        id: 'act_inline_${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        startUtc: startLocal.toUtc(),
        endUtc: endLocal.toUtc(),
        categoryId: _selectedCategoryId,
        sourceVersion: SourceVersion.manual,
        updatedAtUtc: DateTime.now().toUtc(),
      ),
    );
    _titleController.clear();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('"$title" 일과 블록을 저장했습니다.')));
  }

  String _fmtTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final categories = widget.store.categories
        .where((c) => c.type != CategoryType.expense)
        .take(5)
        .toList();
    if (categories.isNotEmpty &&
        !categories.any((c) => c.id == _selectedCategoryId)) {
      _selectedCategoryId = categories.first.id;
    }

    final tday = context.tdayColors;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
        side: BorderSide(
          color: tday.mintGlowBorder.withValues(alpha: 0.75),
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '새 일과 블록 카드형 작성',
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(TdayRadius.xs),
                  ),
                  child: Text(
                    '빠른 카드 작성',
                    style: tt.labelSmall?.copyWith(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              children: [
                _QuickModalChip(
                  icon: Icons.task_alt,
                  label: '할 일',
                  onTap: widget.onAuthorTodo,
                ),
                _QuickModalChip(
                  icon: Icons.event_rounded,
                  label: '예정',
                  onTap: widget.onAuthorSchedule,
                ),
                _QuickModalChip(
                  icon: Icons.loop_rounded,
                  label: '루틴',
                  onTap: widget.onAuthorHabit,
                ),
                _QuickModalChip(
                  icon: Icons.payments_outlined,
                  label: '지출',
                  onTap: widget.onAuthorExpense,
                ),
                _QuickModalChip(
                  icon: Icons.auto_awesome,
                  label: 'AI 3초 기록',
                  onTap: widget.onOpenQuickCapture,
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s16),
            Text(
              '1. 카테고리 아이콘 선택',
              style: tt.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            Row(
              children: [
                for (var i = 0; i < categories.length; i++) ...[
                  if (i > 0) const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(
                        () => _selectedCategoryId = categories[i].id,
                      ),
                      borderRadius: BorderRadius.circular(TdayRadius.md),
                      child: Container(
                        height: 62,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedCategoryId == categories[i].id
                              ? cs.primaryContainer
                              : cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(TdayRadius.md),
                          border: Border.all(
                            color: _selectedCategoryId == categories[i].id
                                ? cs.primary
                                : cs.outlineVariant,
                            width: _selectedCategoryId == categories[i].id
                                ? 1.5
                                : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TdayCategoryBadgeAvatar(
                              tone: categories[i].tone,
                              iconName: categories[i].iconName,
                              categoryName: categories[i].name,
                              size: 26,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              categories[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.labelSmall?.copyWith(
                                fontWeight:
                                    _selectedCategoryId == categories[i].id
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: TdaySpace.s16),
            Text(
              '2. 시간 & 활동 내용',
              style: tt.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            Row(
              children: [
                Expanded(
                  child: _TimeFieldBox(
                    label: '시작 시각',
                    value: _fmtTime(_startTime),
                    onTap: () => _pickTime(isStart: true),
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: _TimeFieldBox(
                    label: '종료 시각',
                    value: _fmtTime(_endTime),
                    onTap: () => _pickTime(isStart: false),
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _titleController,
                    decoration: const InputDecoration(
                      labelText: '활동 제목',
                      hintText: '예: 저녁 독서 및 회고',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s16),
            FilledButton.icon(
              onPressed: _saveBlock,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('타임라인 블록 저장'),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickModalChip extends StatelessWidget {
  const _QuickModalChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: Icon(icon, size: 15),
      label: Text(label),
      onPressed: onTap,
    );
  }
}

class _TimeFieldBox extends StatelessWidget {
  const _TimeFieldBox({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(TdayRadius.md),
          border: Border.all(color: cs.outline),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            Text(
              value,
              style: tt.bodyMedium?.tabular.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
