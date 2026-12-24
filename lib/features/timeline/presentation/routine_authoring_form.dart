import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// Sky+Pastel routine authoring form embedded in the `루틴` tab of
/// [BlockEditorModal].
class RoutineAuthoringForm extends StatefulWidget {
  const RoutineAuthoringForm({
    super.key,
    required this.store,
    required this.selectedDayStart,
    this.topHeader,
  });

  final TdayStore store;
  final DateTime selectedDayStart;
  final Widget? topHeader;

  @override
  State<RoutineAuthoringForm> createState() => _RoutineAuthoringFormState();
}

class _RoutineAuthoringFormState extends State<RoutineAuthoringForm> {
  static const _weekdayLabels = [
    (day: 1, label: '월'),
    (day: 2, label: '화'),
    (day: 3, label: '수'),
    (day: 4, label: '목'),
    (day: 5, label: '금'),
    (day: 6, label: '토'),
    (day: 7, label: '일'),
  ];

  late DateTime _startDate;
  late DateTime _endDate;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late String _categoryId;
  final Set<int> _weekdays = {1, 2, 3, 4, 5};
  final TextEditingController _titleController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _startDate = DateTime(
      widget.selectedDayStart.year,
      widget.selectedDayStart.month,
      widget.selectedDayStart.day,
    );
    _endDate = _startDate.add(const Duration(days: 30));
    _startTime = const TimeOfDay(hour: 9, minute: 0);
    _endTime = const TimeOfDay(hour: 10, minute: 0);
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense)
        .toList();
    _categoryId = timeCats.isNotEmpty
        ? timeCats.first.id
        : widget.store.categories.first.id;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  int _durationMinutes() {
    final startMin = _startTime.hour * 60 + _startTime.minute;
    var endMin = _endTime.hour * 60 + _endTime.minute;
    if (endMin <= startMin) {
      endMin += 24 * 60;
    }
    return (endMin - startMin).clamp(15, 24 * 60);
  }

  void _save() {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('활동 내용을 입력해 주세요.')));
      return;
    }
    if (_endDate.isBefore(_startDate)) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('종료일은 시작일과 같거나 이후여야 합니다.')),
        );
      return;
    }
    if (_weekdays.isEmpty) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('반복 요일을 1개 이상 선택해 주세요.')));
      return;
    }

    final sortedWeekdays = _weekdays.toList()..sort();
    final startMinute = _startTime.hour * 60 + _startTime.minute;
    final duration = _durationMinutes();

    widget.store.upsertRoutineTemplate(
      RoutineTemplate(
        id: 'rt_${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        categoryId: _categoryId,
        defaultDurationMinutes: duration,
        preferredStartMinuteOfDay: startMinute,
        weekdays: sortedWeekdays,
        startDateLocal: _startDate,
        endDateLocal: _endDate,
        blocks: [
          RoutineTemplateBlock(
            title: title,
            categoryId: _categoryId,
            startMinuteOfDay: startMinute,
            durationMinutes: duration,
          ),
        ],
        isActive: true,
        updatedAtUtc: DateTime.now().toUtc(),
      ),
    );
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('루틴을 저장했습니다.')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense || c.id == _categoryId)
        .toList();

    return TdayAuthoringShell(
      heroIcon: Icons.repeat_rounded,
      title: '새 루틴 추가',
      subtitle: '반복 기간, 요일, 시간 구간과 활동 내용을 설정합니다',
      submitLabel: '루틴 저장',
      onSubmit: _save,
      children: [
        if (widget.topHeader != null) widget.topHeader!,
        TdayAuthoringSectionCard(
          icon: Icons.date_range_outlined,
          title: '반복 기간 & 요일',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TdayDatePickerField(
                      label: '시작일',
                      date: _startDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                      onChanged: (d) => setState(() {
                        _startDate = d;
                        if (_endDate.isBefore(d)) _endDate = d;
                      }),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TdayDatePickerField(
                      label: '종료일',
                      date: _endDate,
                      firstDate: _startDate,
                      lastDate: DateTime(2035),
                      onChanged: (d) => setState(() => _endDate = d),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s12),
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s8,
                children: [
                  for (final w in _weekdayLabels)
                    FilterChip(
                      label: Text(w.label),
                      selected: _weekdays.contains(w.day),
                      selectedColor: cs.primaryContainer,
                      checkmarkColor: cs.primary,
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _weekdays.add(w.day);
                          } else {
                            _weekdays.remove(w.day);
                          }
                        });
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '반복 시간 구간',
          child: Row(
            children: [
              Expanded(
                child: TdayTimePickerField(
                  label: '시작 시간',
                  time: _startTime,
                  onChanged: (t) => setState(() => _startTime = t),
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: TdayTimePickerField(
                  label: '종료 시간',
                  time: _endTime,
                  onChanged: (t) => setState(() => _endTime = t),
                ),
              ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리 & 활동 내용',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdayAuthoringCategoryPicker(
                categories: timeCats,
                selectedId: _categoryId,
                onSelected: (cat) => setState(() => _categoryId = cat.id),
              ),
              const SizedBox(height: TdaySpace.s12),
              TextField(
                controller: _titleController,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '예: 아침 러닝 30분',
                ).copyWith(labelText: '활동 내용'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
