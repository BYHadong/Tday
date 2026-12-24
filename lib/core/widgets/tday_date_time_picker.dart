import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';

/// Formats [date] as `YYYY.MM.DD`.
String formatTdayDateDot(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y.$m.$d';
}

/// Formats [time] as `hh:mm AM` or `hh:mm PM`.
String formatTdayTimeAmPm(TimeOfDay time) {
  final period = time.hour >= 12 ? 'PM' : 'AM';
  final h12 = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final h = h12.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m $period';
}

/// Opens the custom Tday date picker dialog (`YYYY년 M월` grid + `초기화`/`완료`).
Future<DateTime?> showTdayDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
  DateTime? resetDate,
}) {
  return showDialog<DateTime>(
    context: context,
    useRootNavigator: true,
    builder: (_) => TdayDatePickerDialog(
      initialDate: initialDate,
      firstDate: firstDate ?? DateTime(2020, 1, 1),
      lastDate: lastDate ?? DateTime(2035, 12, 31),
      resetDate: resetDate,
    ),
  );
}

/// Opens the custom 15-minute Tday time picker dialog (`AM`/`PM` + `-15분`/`+15분` + 15분 그리드).
Future<TimeOfDay?> showTdayTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String title = '시간 선택',
}) {
  return showDialog<TimeOfDay>(
    context: context,
    useRootNavigator: true,
    builder: (_) =>
        TdayTimePickerDialog(initialTime: initialTime, title: title),
  );
}

/// Dropdown-styled date field opening [showTdayDatePicker].
class TdayDatePickerField extends StatefulWidget {
  const TdayDatePickerField({
    super.key,
    required this.date,
    required this.onChanged,
    this.label,
    this.firstDate,
    this.lastDate,
  });

  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final String? label;
  final DateTime? firstDate;
  final DateTime? lastDate;

  @override
  State<TdayDatePickerField> createState() => _TdayDatePickerFieldState();
}

class _TdayDatePickerFieldState extends State<TdayDatePickerField> {
  bool _isOpen = false;

  Future<void> _open() async {
    setState(() => _isOpen = true);
    final picked = await showTdayDatePicker(
      context: context,
      initialDate: widget.date,
      firstDate: widget.firstDate,
      lastDate: widget.lastDate,
    );
    if (!mounted) return;
    setState(() => _isOpen = false);
    if (picked != null) {
      widget.onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    return InkWell(
      onTap: _open,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s12,
          vertical: TdaySpace.s8,
        ),
        decoration: BoxDecoration(
          color: tday.authoringFieldBg,
          borderRadius: BorderRadius.circular(TdayRadius.md),
          border: Border.all(
            color: _isOpen ? cs.primary : cs.outlineVariant,
            width: _isOpen ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 16,
              color: _isOpen ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: TdaySpace.s8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.label != null)
                    Text(
                      widget.label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatTdayDateDot(widget.date),
                      maxLines: 1,
                      softWrap: false,
                      style: tt.bodyMedium?.tabular.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              _isOpen
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: _isOpen ? cs.primary : cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// Dropdown-styled 15-minute time field opening [showTdayTimePicker].
class TdayTimePickerField extends StatefulWidget {
  const TdayTimePickerField({
    super.key,
    required this.time,
    required this.onChanged,
    this.label,
    this.title = '시간 선택',
  });

  final TimeOfDay time;
  final ValueChanged<TimeOfDay> onChanged;
  final String? label;
  final String title;

  @override
  State<TdayTimePickerField> createState() => _TdayTimePickerFieldState();
}

class _TdayTimePickerFieldState extends State<TdayTimePickerField> {
  bool _isOpen = false;

  Future<void> _open() async {
    setState(() => _isOpen = true);
    final picked = await showTdayTimePicker(
      context: context,
      initialTime: widget.time,
      title: widget.title,
    );
    if (!mounted) return;
    setState(() => _isOpen = false);
    if (picked != null) {
      widget.onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    return InkWell(
      onTap: _open,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s12,
          vertical: TdaySpace.s8,
        ),
        decoration: BoxDecoration(
          color: tday.authoringFieldBg,
          borderRadius: BorderRadius.circular(TdayRadius.md),
          border: Border.all(
            color: _isOpen ? cs.primary : cs.outlineVariant,
            width: _isOpen ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.schedule_rounded,
              size: 16,
              color: _isOpen ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: TdaySpace.s8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.label != null)
                    Text(
                      widget.label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatTdayTimeAmPm(widget.time),
                      maxLines: 1,
                      softWrap: false,
                      style: tt.bodyMedium?.tabular.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              _isOpen
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: _isOpen ? cs.primary : cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// Combined date + start/end time range picker with optional all-day toggle.
class TdayDateTimeRangePicker extends StatelessWidget {
  const TdayDateTimeRangePicker({
    super.key,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.onDateChanged,
    required this.onStartTimeChanged,
    required this.onEndTimeChanged,
    this.showAllDayToggle = false,
    this.isAllDay = false,
    this.onAllDayChanged,
  });

  final DateTime date;
  final TimeOfDay startTime;
  final TimeOfDay endTime;
  final ValueChanged<DateTime> onDateChanged;
  final ValueChanged<TimeOfDay> onStartTimeChanged;
  final ValueChanged<TimeOfDay> onEndTimeChanged;
  final bool showAllDayToggle;
  final bool isAllDay;
  final ValueChanged<bool>? onAllDayChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TdayDatePickerField(label: '날짜', date: date, onChanged: onDateChanged),
        if (showAllDayToggle && onAllDayChanged != null) ...[
          const SizedBox(height: TdaySpace.s8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('종일'),
            value: isAllDay,
            onChanged: onAllDayChanged,
          ),
        ],
        if (!isAllDay) ...[
          const SizedBox(height: TdaySpace.s8),
          Row(
            children: [
              Expanded(
                child: TdayTimePickerField(
                  label: '시작',
                  time: startTime,
                  title: '시작 시각',
                  onChanged: onStartTimeChanged,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: TdayTimePickerField(
                  label: '종료',
                  time: endTime,
                  title: '종료 시각',
                  onChanged: onEndTimeChanged,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Custom calendar dialog with month navigation and `초기화`/`완료` pill buttons.
class TdayDatePickerDialog extends StatefulWidget {
  const TdayDatePickerDialog({
    super.key,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    this.resetDate,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime? resetDate;

  @override
  State<TdayDatePickerDialog> createState() => _TdayDatePickerDialogState();
}

class _TdayDatePickerDialogState extends State<TdayDatePickerDialog> {
  late DateTime _selectedDate;
  late DateTime _focusedMonth;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
    _focusedMonth = DateTime(_selectedDate.year, _selectedDate.month, 1);
  }

  void _shiftMonth(int delta) {
    final candidate = DateTime(
      _focusedMonth.year,
      _focusedMonth.month + delta,
      1,
    );
    final minMonth = DateTime(widget.firstDate.year, widget.firstDate.month, 1);
    final maxMonth = DateTime(widget.lastDate.year, widget.lastDate.month, 1);
    if (candidate.isBefore(minMonth) || candidate.isAfter(maxMonth)) return;
    setState(() => _focusedMonth = candidate);
  }

  void _reset() {
    final target = widget.resetDate ?? DateTime.now();
    final norm = DateTime(target.year, target.month, target.day);
    setState(() {
      _selectedDate = norm;
      _focusedMonth = DateTime(norm.year, norm.month, 1);
    });
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final firstOfMonth = _focusedMonth;
    final leadingEmpty = firstOfMonth.weekday % 7; // Sunday = 0
    final gridStart = firstOfMonth.subtract(Duration(days: leadingEmpty));
    final days = List<DateTime>.generate(
      42,
      (i) => DateTime(gridStart.year, gridStart.month, gridStart.day + i),
    );
    const weekdays = ['일', '월', '화', '수', '목', '금', '토'];

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s16,
        vertical: TdaySpace.s24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 368),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: '이전 달',
                    onPressed: () => _shiftMonth(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      '${_focusedMonth.year}년 ${_focusedMonth.month}월',
                      textAlign: TextAlign.center,
                      style: tt.titleMedium?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '다음 달',
                    onPressed: () => _shiftMonth(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Center(
                        child: Text(
                          weekdays[i],
                          style: tt.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: i == 0
                                ? cs.error
                                : (i == 6 ? cs.primary : cs.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              for (var week = 0; week < 6; week++)
                Row(
                  children: [
                    for (var col = 0; col < 7; col++)
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final day = days[week * 7 + col];
                            final inMonth = day.month == _focusedMonth.month;
                            final isSelected = _isSameDay(day, _selectedDate);
                            final isToday = _isSameDay(day, today);
                            final isEnabled =
                                !day.isBefore(widget.firstDate) &&
                                !day.isAfter(widget.lastDate);

                            return Center(
                              child: InkWell(
                                onTap: isEnabled
                                    ? () => setState(() {
                                        _selectedDate = day;
                                        _focusedMonth = DateTime(
                                          day.year,
                                          day.month,
                                          1,
                                        );
                                      })
                                    : null,
                                customBorder: const CircleBorder(),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSelected ? cs.primary : null,
                                    border: !isSelected && isToday
                                        ? Border.all(
                                            color: cs.primary,
                                            width: 1.5,
                                          )
                                        : null,
                                  ),
                                  child: Text(
                                    '${day.day}',
                                    style: tt.bodyMedium?.tabular.copyWith(
                                      fontWeight: isSelected || isToday
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? cs.onPrimary
                                          : !isEnabled
                                          ? cs.outline.withValues(alpha: 0.4)
                                          : !inMonth
                                          ? cs.outline
                                          : col == 0
                                          ? cs.error
                                          : col == 6
                                          ? cs.primary
                                          : cs.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: TdaySpace.s16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _reset,
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('초기화'),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(_selectedDate),
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('완료'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Custom 15-minute granularity time picker dialog with AM/PM toggle and `-15분`/`+15분` step buttons.
class TdayTimePickerDialog extends StatefulWidget {
  const TdayTimePickerDialog({
    super.key,
    required this.initialTime,
    this.title = '시간 선택',
  });

  final TimeOfDay initialTime;
  final String title;

  @override
  State<TdayTimePickerDialog> createState() => _TdayTimePickerDialogState();
}

class _TdayTimePickerDialogState extends State<TdayTimePickerDialog> {
  late int _minutesFromMidnight;

  @override
  void initState() {
    super.initState();
    _minutesFromMidnight =
        widget.initialTime.hour * 60 + widget.initialTime.minute;
  }

  TimeOfDay get _currentTime => TimeOfDay(
    hour: (_minutesFromMidnight ~/ 60) % 24,
    minute: _minutesFromMidnight % 60,
  );

  bool get _isPm => (_minutesFromMidnight ~/ 60) >= 12;

  void _stepMinutes(int delta) {
    final snapped = ((_minutesFromMidnight / 15).round() * 15) + delta;
    setState(() {
      _minutesFromMidnight = ((snapped % 1440) + 1440) % 1440;
    });
  }

  void _setAmPm(bool pm) {
    final cur = _currentTime;
    final h12 = cur.hour % 12;
    final nextHour = pm ? h12 + 12 : h12;
    setState(() {
      _minutesFromMidnight = nextHour * 60 + cur.minute;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final cur = _currentTime;
    final hh24 =
        '${cur.hour.toString().padLeft(2, '0')}:${cur.minute.toString().padLeft(2, '0')}';

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s16,
        vertical: TdaySpace.s24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 540),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: TdaySpace.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: TdaySpace.s12,
                ),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(TdayRadius.lg),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatTdayTimeAmPm(cur),
                            style: tt.titleLarge?.tabular.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '24시간 표기 $hh24',
                            style: tt.labelSmall?.tabular.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      key: const ValueKey('time_picker_minus_15'),
                      onPressed: () => _stepMinutes(-15),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(56, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('-15분'),
                    ),
                    const SizedBox(width: TdaySpace.s4),
                    OutlinedButton(
                      key: const ValueKey('time_picker_plus_15'),
                      onPressed: () => _stepMinutes(15),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(56, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('+15분'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('오전 AM')),
                      selected: !_isPm,
                      onSelected: (_) => _setAmPm(false),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('오후 PM')),
                      selected: _isPm,
                      onSelected: (_) => _setAmPm(true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var hOffset = 0; hOffset < 12; hOffset++) ...[
                        if (hOffset > 0) const SizedBox(height: 6),
                        Row(
                          children: [
                            for (var q = 0; q < 4; q++) ...[
                              if (q > 0) const SizedBox(width: 6),
                              Expanded(
                                child: Builder(
                                  builder: (context) {
                                    final hour24 = (_isPm ? 12 : 0) + hOffset;
                                    final min = q * 15;
                                    final hLabel = hOffset == 0 ? 12 : hOffset;
                                    final slotLabel =
                                        '${hLabel.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
                                    final selected =
                                        cur.hour == hour24 && cur.minute == min;
                                    return InkWell(
                                      onTap: () => setState(() {
                                        _minutesFromMidnight =
                                            hour24 * 60 + min;
                                      }),
                                      borderRadius: BorderRadius.circular(
                                        TdayRadius.sm,
                                      ),
                                      child: Container(
                                        height: 36,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? cs.primary
                                              : cs.surfaceContainerLow,
                                          borderRadius: BorderRadius.circular(
                                            TdayRadius.sm,
                                          ),
                                          border: Border.all(
                                            color: selected
                                                ? cs.primary
                                                : cs.outlineVariant,
                                          ),
                                        ),
                                        child: Text(
                                          slotLabel,
                                          style: tt.labelMedium?.tabular
                                              .copyWith(
                                                fontWeight: selected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: selected
                                                    ? cs.onPrimary
                                                    : cs.onSurface,
                                              ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TdaySpace.s16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setState(() {
                        _minutesFromMidnight =
                            widget.initialTime.hour * 60 +
                            widget.initialTime.minute;
                      }),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('초기화'),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(cur),
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('완료'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
