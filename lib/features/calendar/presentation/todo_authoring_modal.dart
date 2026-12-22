import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'calendar_widgets.dart';

/// Unified card-based authoring modal for Todo, Schedule, and Habit (루틴).
class TodoAuthoringModal extends StatefulWidget {
  const TodoAuthoringModal({
    super.key,
    required this.store,
    required this.initialDate,
    required this.initialTab,
    this.existing,
  });

  final TdayStore store;
  final DateTime initialDate;
  final CalendarDetailTab initialTab;
  final TodoSchedule? existing;

  @override
  State<TodoAuthoringModal> createState() => _TodoAuthoringModalState();
}

class _TodoAuthoringModalState extends State<TodoAuthoringModal> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _memoCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _timeCtrl;
  late TodoType _type;
  late DateTime _date;
  String? _categoryId;
  String _repeat = '매일';

  static const _timePresets = ['09:00', '12:00', '18:00', '21:00'];
  static const _repeatOptions = ['매일', '평일', '주말'];
  static const _unitPresets = ['30분', '1시간', '2L', '10분'];

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleCtrl = TextEditingController(text: existing?.title ?? '');
    _memoCtrl = TextEditingController();
    _unitCtrl = TextEditingController(text: existing?.targetUnit ?? '');
    final localDue = existing?.dueAtUtc?.toLocal();
    _date = localDue != null
        ? DateTime(localDue.year, localDue.month, localDue.day)
        : DateTime(
            widget.initialDate.year,
            widget.initialDate.month,
            widget.initialDate.day,
          );
    final initialTime = localDue != null
        ? '${localDue.hour.toString().padLeft(2, '0')}:${localDue.minute.toString().padLeft(2, '0')}'
        : '10:00';
    _timeCtrl = TextEditingController(text: initialTime);
    _type =
        existing?.type ??
        switch (widget.initialTab) {
          CalendarDetailTab.todo => TodoType.todo,
          CalendarDetailTab.schedule => TodoType.schedule,
          CalendarDetailTab.habit => TodoType.habit,
        };
    _categoryId = existing?.categoryId;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _memoCtrl.dispose();
    _unitCtrl.dispose();
    _timeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  (int, int) _parseTime(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length == 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
        return (h, m);
      }
    }
    return (10, 0);
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;
    final (hour, minute) = _parseTime(_timeCtrl.text);
    final due = DateTime(
      _date.year,
      _date.month,
      _date.day,
      hour,
      minute,
    ).toUtc();
    final existing = widget.existing;
    final item = TodoSchedule(
      id: existing?.id ?? 'todo_${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      type: _type,
      dueAtUtc: due,
      isCompleted: existing?.isCompleted ?? false,
      categoryId: _categoryId,
      targetUnit: _unitCtrl.text.trim().isEmpty ? null : _unitCtrl.text.trim(),
    );
    widget.store.upsertTodo(item);
    Navigator.of(context).pop((action: 'upsert', item: item));
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final dateLabel =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

    return TdayAuthoringShell(
      heroIcon: switch (_type) {
        TodoType.todo => Icons.task_alt,
        TodoType.schedule => Icons.event_rounded,
        TodoType.habit => Icons.loop_rounded,
      },
      title: existing == null ? '할 일 · 예정 · 루틴 카드 작성' : '할 일 · 예정 · 루틴 수정 · 삭제',
      subtitle: '유형·일시·반복 주기와 캘린더 프로필을 카드로 설정합니다',
      leadingFooterAction: existing == null
          ? null
          : TdayAuthoringDestructiveButton(
              label: '삭제',
              tooltip: '일정 삭제',
              onPressed: () {
                widget.store.deleteTodo(existing.id);
                Navigator.of(context).pop((action: 'delete', item: existing));
              },
            ),
      onSubmit: _submit,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '유형',
          child: TdayAuthoringIconTileRow<TodoType>(
            options: const [
              TdayAuthoringIconTileOption(
                value: TodoType.todo,
                label: '할일',
                icon: Icons.task_alt,
              ),
              TdayAuthoringIconTileOption(
                value: TodoType.schedule,
                label: '예정',
                icon: Icons.event_rounded,
              ),
              TdayAuthoringIconTileOption(
                value: TodoType.habit,
                label: '루틴',
                icon: Icons.loop_rounded,
              ),
            ],
            selected: _type,
            onSelected: (v) => setState(() => _type = v),
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.edit_outlined,
          title: '내용',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '예: 물프 발표 슬라이드 점검',
                ).copyWith(labelText: '제목'),
              ),
              if (_type == TodoType.schedule) ...[
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: _memoCtrl,
                  decoration: TdayAuthoringInputDecoration.of(
                    context,
                    hintText: '장소 또는 메모를 입력하세요',
                  ).copyWith(labelText: '장소 또는 메모 (선택)'),
                ),
              ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '날짜 및 시간',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: Text(dateLabel, style: const TextStyle().tabular),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      controller: _timeCtrl,
                      decoration: TdayAuthoringInputDecoration.of(context)
                          .copyWith(labelText: '시간 (HH:mm)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: _timePresets,
                onTap: (preset) => setState(() => _timeCtrl.text = preset),
              ),
            ],
          ),
        ),
        if (_type == TodoType.habit)
          TdayAuthoringSectionCard(
            icon: Icons.loop_rounded,
            title: '루틴 설정',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: TdaySpace.s8,
                  runSpacing: TdaySpace.s8,
                  children: [
                    for (final r in _repeatOptions)
                      ChoiceChip(
                        label: Text(r),
                        selected: _repeat == r,
                        onSelected: (_) => setState(() => _repeat = r),
                      ),
                  ],
                ),
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: _unitCtrl,
                  decoration: TdayAuthoringInputDecoration.of(context)
                      .copyWith(labelText: '목표 단위 (예: 2L, 30분)'),
                ),
                const SizedBox(height: TdaySpace.s8),
                TdayAuthoringQuickChips(
                  labels: _unitPresets,
                  onTap: (u) => setState(() => _unitCtrl.text = u),
                ),
              ],
            ),
          ),
        TdayAuthoringSectionCard(
          icon: Icons.folder_outlined,
          title: '카테고리',
          child: TdayAuthoringCategoryPicker(
            categories: widget.store.categories,
            selectedId: _categoryId,
            onSelected: (cat) => setState(
              () => _categoryId = _categoryId == cat.id ? null : cat.id,
            ),
          ),
        ),
      ],
    );
  }
}
