import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';

/// Formats [date] as `YYYY-MM-dd`.
String formatTdayDateDot(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Formats [time] as 24-hour `HH:mm`.
String formatTdayTimeAmPm(TimeOfDay time) {
  final h = time.hour.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// Builds ordered 15-minute time slots, inserting [current] if off-grid.
List<TimeOfDay> buildQuarterHourTimeSlots(TimeOfDay current) {
  final slots = <TimeOfDay>[
    for (var m = 0; m < 24 * 60; m += 15)
      TimeOfDay(hour: m ~/ 60, minute: m % 60),
  ];
  final curMin = current.hour * 60 + current.minute;
  if (curMin % 15 != 0) {
    final insertIdx = slots.indexWhere((s) => s.hour * 60 + s.minute > curMin);
    if (insertIdx == -1) {
      slots.add(current);
    } else {
      slots.insert(insertIdx, current);
    }
  }
  return slots;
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

/// Opens a compact 15-minute scrollable time picker dialog for callers without a field anchor.
Future<TimeOfDay?> showTdayTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String title = '시간 선택',
}) {
  final slots = buildQuarterHourTimeSlots(initialTime);
  return showDialog<TimeOfDay>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 360),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s8,
                  vertical: TdaySpace.s4,
                ),
                child: Text(
                  title,
                  style: Theme.of(ctx).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: TdaySpace.s4),
              Expanded(
                child: _QuarterHourTimeList(
                  slots: slots,
                  selected: initialTime,
                  maxHeight: 280,
                  onSelected: (t) => Navigator.of(ctx).pop(t),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Inline card-styled date field opening [showTdayDatePicker].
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
        constraints: const BoxConstraints(minHeight: 54),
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
                      style: tt.titleMedium?.tabular.copyWith(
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

/// Inline card-styled 15-minute time field opening an anchored dropdown popover.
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
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;

  bool get _isOpen => _overlayEntry != null;

  @override
  void dispose() {
    _removeOverlay(notify: false);
    super.dispose();
  }

  void _removeOverlay({bool notify = true}) {
    _overlayEntry?.remove();
    _overlayEntry = null;
    if (notify && mounted) {
      setState(() {});
    }
  }

  void _toggle() {
    if (_isOpen) {
      _removeOverlay();
      return;
    }
    final renderBox = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (renderBox == null || overlay == null) return;

    final fieldSize = renderBox.size;
    final fieldOffset = renderBox.localToGlobal(Offset.zero);
    final media = MediaQuery.of(context);
    final screenH = media.size.height;
    final safeTop = media.padding.top + 8.0;
    final safeBottom = screenH - media.padding.bottom - 8.0;

    final availableBelow = math.max(
      0.0,
      safeBottom - (fieldOffset.dy + fieldSize.height + 6.0),
    );
    final availableAbove = math.max(0.0, fieldOffset.dy - safeTop - 6.0);
    final openBelow =
        availableBelow >= 180.0 || availableBelow >= availableAbove;
    final maxDropdownHeight = math
        .min(280.0, openBelow ? availableBelow : availableAbove)
        .clamp(120.0, 280.0);
    final dropdownWidth = math.max(fieldSize.width, 160.0);
    final slots = buildQuarterHourTimeSlots(widget.time);

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) {
        final cs = Theme.of(overlayContext).colorScheme;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _removeOverlay,
                child: const SizedBox.expand(),
              ),
            ),
            CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              targetAnchor: openBelow
                  ? Alignment.bottomLeft
                  : Alignment.topLeft,
              followerAnchor: openBelow
                  ? Alignment.topLeft
                  : Alignment.bottomLeft,
              offset: Offset(0, openBelow ? 6.0 : -6.0),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _removeOverlay,
                },
                child: Material(
                  elevation: 8,
                  color: cs.surfaceContainerLowest,
                  surfaceTintColor: cs.surfaceTint,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(TdayRadius.lg),
                    side: BorderSide(color: cs.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: dropdownWidth,
                    height: maxDropdownHeight,
                    child: _QuarterHourTimeList(
                      slots: slots,
                      selected: widget.time,
                      maxHeight: maxDropdownHeight,
                      onSelected: (picked) {
                        _removeOverlay();
                        widget.onChanged(picked);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    overlay.insert(_overlayEntry!);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    return CompositedTransformTarget(
      link: _layerLink,
      child: InkWell(
        onTap: _toggle,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 54),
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
                        style: tt.titleMedium?.tabular.copyWith(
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
      ),
    );
  }
}

class _QuarterHourTimeList extends StatefulWidget {
  const _QuarterHourTimeList({
    required this.slots,
    required this.selected,
    required this.maxHeight,
    required this.onSelected,
  });

  final List<TimeOfDay> slots;
  final TimeOfDay selected;
  final double maxHeight;
  final ValueChanged<TimeOfDay> onSelected;

  @override
  State<_QuarterHourTimeList> createState() => _QuarterHourTimeListState();
}

class _QuarterHourTimeListState extends State<_QuarterHourTimeList> {
  static const double _itemExtent = 42.0;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    final selectedIdx = widget.slots.indexWhere(
      (s) =>
          s.hour == widget.selected.hour && s.minute == widget.selected.minute,
    );
    final rawOffset = selectedIdx <= 0
        ? 0.0
        : (selectedIdx * _itemExtent) -
              (widget.maxHeight / 2) +
              (_itemExtent / 2);
    _scrollController = ScrollController(
      initialScrollOffset: math.max(0.0, rawOffset),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(vertical: TdaySpace.s4),
      itemExtent: _itemExtent,
      itemCount: widget.slots.length,
      itemBuilder: (context, idx) {
        final slot = widget.slots[idx];
        final isSelected =
            slot.hour == widget.selected.hour &&
            slot.minute == widget.selected.minute;
        return InkWell(
          onTap: () => widget.onSelected(slot),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s12),
            color: isSelected
                ? cs.primaryContainer.withValues(alpha: 0.5)
                : Colors.transparent,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    formatTdayTimeAmPm(slot),
                    style: tt.bodyMedium?.tabular.copyWith(
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: isSelected ? cs.primary : cs.onSurface,
                    ),
                  ),
                ),
                if (isSelected)
                  Icon(Icons.check_rounded, size: 18, color: cs.primary),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Combined date + start/end time range picker with optional all-day toggle
/// and duration summary footer.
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

  String _durationSummary() {
    final sMin = startTime.hour * 60 + startTime.minute;
    var eMin = endTime.hour * 60 + endTime.minute;
    if (eMin <= sMin) eMin += 24 * 60;
    final diff = eMin - sMin;
    final h = diff ~/ 60;
    final m = diff % 60;
    if (h > 0 && m > 0) return '총 $h시간 $m분';
    if (h > 0) return '총 $h시간';
    return '총 $m분';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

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
                  label: '시작 시간',
                  time: startTime,
                  title: '시작 시간',
                  onChanged: onStartTimeChanged,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: TdayTimePickerField(
                  label: '종료 시간',
                  time: endTime,
                  title: '종료 시간',
                  onChanged: onEndTimeChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: TdaySpace.s4),
          Text(
            _durationSummary(),
            style: tt.labelSmall?.tabular.copyWith(color: cs.onSurfaceVariant),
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
    final leadingEmpty = firstOfMonth.weekday % 7;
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
