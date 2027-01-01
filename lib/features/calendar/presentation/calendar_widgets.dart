import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import 'calendar_profile_palette.dart';
import 'calendar_schedule_grouping.dart';
import 'schedule_filter_dialog.dart';
import 'upcoming_todo_bundler.dart';

enum CalendarDetailTab { todo, schedule, habit }

/// Monthly/weekly calendar header and day grid with in-cell item pills.
class CalendarMonthGrid extends StatefulWidget {
  const CalendarMonthGrid({
    super.key,
    required this.focusedMonth,
    required this.selectedDate,
    required this.today,
    required this.isWeekly,
    required this.todos,
    required this.reservations,
    required this.habitLogs,
    required this.routineDateKeys,
    required this.expenseDateKeys,
    required this.onToggleWeekly,
    required this.onChangeMonth,
    required this.onSelectDate,
    this.profileColors = const {},
    this.showHeader = true,
    this.bottomLegend,
    this.onJumpToday,
    this.onAddItem,
    this.onPickDate,
    this.onChangeWeek,
    this.onOpenProfileSettings,
    this.profileButtonLabel,
    this.missingDiaryDateKeys = const {},
    this.checkedMissingDiaryDateKeys = const {},
    this.writtenDiaryDateKeys = const {},
  });

  final DateTime focusedMonth;
  final DateTime selectedDate;
  final DateTime today;
  final bool isWeekly;
  final bool showHeader;
  final Widget? bottomLegend;
  final List<TodoSchedule> todos;
  final List<Reservation> reservations;
  final List<HabitLog> habitLogs;
  final Set<String> routineDateKeys;
  final Set<String> expenseDateKeys;
  final ValueChanged<bool> onToggleWeekly;
  final ValueChanged<int> onChangeMonth;
  final ValueChanged<DateTime> onSelectDate;
  final Map<String, CalendarProfileColorStyle> profileColors;
  final VoidCallback? onJumpToday;
  final VoidCallback? onAddItem;
  final VoidCallback? onPickDate;
  final ValueChanged<int>? onChangeWeek;
  final VoidCallback? onOpenProfileSettings;
  final String? profileButtonLabel;
  final Set<String> missingDiaryDateKeys;
  final Set<String> checkedMissingDiaryDateKeys;
  final Set<String> writtenDiaryDateKeys;

  @override
  State<CalendarMonthGrid> createState() => _CalendarMonthGridState();
}

class _CalendarMonthGridState extends State<CalendarMonthGrid>
    with SingleTickerProviderStateMixin {
  late final AnimationController _snapCtrl;
  Animation<double>? _snapAnim;
  double _dragOffset = 0;
  int _slideDirection = 1;

  @override
  void initState() {
    super.initState();
    _snapCtrl =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 180),
        )..addListener(() {
          if (_snapAnim != null && mounted) {
            setState(() => _dragOffset = _snapAnim!.value);
          }
        });
  }

  @override
  void didUpdateWidget(covariant CalendarMonthGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusedMonth != widget.focusedMonth) {
      _slideDirection = widget.focusedMonth.isAfter(oldWidget.focusedMonth)
          ? 1
          : -1;
    } else if (oldWidget.selectedDate != widget.selectedDate &&
        widget.isWeekly) {
      _slideDirection = widget.selectedDate.isAfter(oldWidget.selectedDate)
          ? 1
          : -1;
    }
  }

  @override
  void dispose() {
    _snapCtrl.dispose();
    super.dispose();
  }

  void _animateBackToZero(Duration duration) {
    if (duration == Duration.zero || _dragOffset == 0) {
      setState(() => _dragOffset = 0);
      return;
    }
    _snapCtrl.duration = duration;
    _snapAnim = Tween<double>(
      begin: _dragOffset,
      end: 0,
    ).animate(CurvedAnimation(parent: _snapCtrl, curve: Curves.easeOutCubic));
    _snapCtrl.forward(from: 0);
  }

  void _triggerPeriodChange(int delta) {
    HapticFeedback.selectionClick();
    _slideDirection = delta;
    setState(() => _dragOffset = 0);
    if (widget.isWeekly && widget.onChangeWeek != null) {
      widget.onChangeWeek!(delta);
    } else {
      widget.onChangeMonth(delta);
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = _buildVisibleDays();
    final weekdays = const ['일', '월', '화', '수', '목', '금', '토'];
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final titleStyle = (isDesktop ? tt.headlineSmall : tt.titleLarge)
        ?.copyWith(fontWeight: FontWeight.w700)
        .tabular;

    final weeks = <List<DateTime>>[];
    for (var i = 0; i < days.length; i += 7) {
      weeks.add(days.sublist(i, i + 7));
    }

    final gridKey = ValueKey(
      widget.isWeekly
          ? 'week_${formatDateKey(days.first)}'
          : 'month_${widget.focusedMonth.year}_${widget.focusedMonth.month}',
    );

    final monthHeaderLabel = InkWell(
      key: const ValueKey('calendar_header_month_picker_button'),
      onTap: widget.onPickDate,
      borderRadius: BorderRadius.circular(TdayRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${widget.focusedMonth.year}년 ${widget.focusedMonth.month}월',
                  maxLines: 1,
                  softWrap: false,
                  style: titleStyle,
                ),
              ),
            ),
            if (widget.onPickDate != null) ...[
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );

    final gridBox = ClipRect(
      child: AnimatedSize(
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 240),
          reverseDuration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final isIncoming = child.key == gridKey;
            final beginOffset = isIncoming
                ? Offset(_slideDirection * 0.14, 0)
                : Offset(-_slideDirection * 0.14, 0);
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: beginOffset,
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: Container(
            key: gridKey,
            decoration: BoxDecoration(
              border: Border.all(color: scheme.outlineVariant, width: 0.75),
              borderRadius: BorderRadius.circular(TdayRadius.md),
            ),
            child: Column(
              children: [
                for (final week in weeks)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final day in week)
                        Expanded(
                          child: _CalendarDayCell(
                            day: day,
                            isDesktop: isDesktop,
                            isWeekly: widget.isWeekly,
                            isToday:
                                formatDateKey(widget.today) ==
                                formatDateKey(day),
                            isSelected:
                                formatDateKey(widget.selectedDate) ==
                                formatDateKey(day),
                            isCurrentMonth:
                                day.month == widget.focusedMonth.month,
                            hasExpense: widget.expenseDateKeys.contains(
                              formatDateKey(day),
                            ),
                            hasMissingDiary: widget.missingDiaryDateKeys
                                .contains(formatDateKey(day)),
                            isCheckedMissingDiary: widget
                                .checkedMissingDiaryDateKeys
                                .contains(formatDateKey(day)),
                            hasWrittenDiary: widget.writtenDiaryDateKeys
                                .contains(formatDateKey(day)),
                            pills: _buildPillsForDay(
                              context,
                              day: day,
                              isSelected:
                                  formatDateKey(widget.selectedDate) ==
                                  formatDateKey(day),
                              isToday:
                                  formatDateKey(widget.today) ==
                                  formatDateKey(day),
                            ),
                            onTap: () => widget.onSelectDate(day),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    return Card(
      child: Padding(
        padding: EdgeInsets.all(isDesktop ? TdaySpace.s16 : TdaySpace.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showHeader) ...[
              if (!isDesktop)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(child: monthHeaderLabel),
                    const SizedBox(width: TdaySpace.s8),
                    SizedBox(
                      width: 112,
                      child: TdayPillTabBar<bool>(
                        compact: true,
                        items: const [
                          TdayPillTabItem(value: false, label: '월'),
                          TdayPillTabItem(value: true, label: '주'),
                        ],
                        selected: widget.isWeekly,
                        onChanged: widget.onToggleWeekly,
                      ),
                    ),
                  ],
                )
              else
                Wrap(
                  spacing: TdaySpace.s8,
                  runSpacing: TdaySpace.s8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Wrap(
                      spacing: TdaySpace.s8,
                      runSpacing: TdaySpace.s4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        monthHeaderLabel,
                        if (widget.onJumpToday != null)
                          OutlinedButton(
                            onPressed: widget.onJumpToday,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: TdaySpace.s12,
                                vertical: TdaySpace.s4,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('오늘'),
                          ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _BorderedChevronButton(
                          tooltip: '이전',
                          icon: Icons.chevron_left,
                          onPressed: () => _triggerPeriodChange(-1),
                        ),
                        const SizedBox(width: TdaySpace.s4),
                        _BorderedChevronButton(
                          tooltip: '다음',
                          icon: Icons.chevron_right,
                          onPressed: () => _triggerPeriodChange(1),
                        ),
                        const SizedBox(width: TdaySpace.s8),
                        SizedBox(
                          width: 116,
                          child: TdayPillTabBar<bool>(
                            compact: true,
                            items: const [
                              TdayPillTabItem(value: false, label: '월'),
                              TdayPillTabItem(value: true, label: '주'),
                            ],
                            selected: widget.isWeekly,
                            onChanged: widget.onToggleWeekly,
                          ),
                        ),
                        if (widget.onAddItem != null) ...[
                          const SizedBox(width: TdaySpace.s12),
                          FilledButton.icon(
                            onPressed: widget.onAddItem,
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('일정·루틴 작성'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              const SizedBox(height: TdaySpace.s12),
            ],
            Row(
              children: [
                for (var i = 0; i < weekdays.length; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekdays[i],
                        style: tt.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: i == 0
                              ? scheme.error
                              : i == 6
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: (details) {
                _snapCtrl.stop();
                setState(() {
                  _dragOffset = (_dragOffset + details.delta.dx * 0.72).clamp(
                    -120.0,
                    120.0,
                  );
                });
              },
              onHorizontalDragEnd: (details) {
                final vx = details.velocity.pixelsPerSecond.dx;
                var delta = 0;
                if (vx < -220 || _dragOffset < -56) {
                  delta = 1;
                } else if (vx > 220 || _dragOffset > 56) {
                  delta = -1;
                }
                if (delta != 0) {
                  _triggerPeriodChange(delta);
                } else {
                  _animateBackToZero(
                    disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                  );
                }
              },
              onHorizontalDragCancel: () => _animateBackToZero(
                disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
              ),
              child: Transform.translate(
                offset: Offset(_dragOffset, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(TdayRadius.md),
                  child: gridBox,
                ),
              ),
            ),
            if (widget.bottomLegend != null) ...[
              const SizedBox(height: TdaySpace.s12),
              widget.bottomLegend!,
            ],
          ],
        ),
      ),
    );
  }

  List<_CellPillData> _buildPillsForDay(
    BuildContext context, {
    required DateTime day,
    required bool isSelected,
    required bool isToday,
  }) {
    final key = formatDateKey(day);
    final scheme = Theme.of(context).colorScheme;
    final successColor =
        Theme.of(context).extension<TdayColors>()?.success ?? scheme.tertiary;
    final items = <_CellPillData>[];

    // 예정: TodoType.schedule & Reservation on day
    for (final t in widget.todos) {
      if (t.type != TodoType.schedule) continue;
      final displayDate = scheduleDisplayDate(t);
      if (displayDate != null && formatDateKey(displayDate) == key) {
        final profileStyle = t.externalCalendarId == null
            ? null
            : widget.profileColors[t.externalCalendarId!];
        final isBday = isBirthdaySchedule(
          t,
          calendarSummary: profileStyle?.label,
        );
        items.add(
          _CellPillData(
            label: t.title,
            icon: isBday ? Icons.cake_outlined : Icons.event_rounded,
            bgColor:
                profileStyle?.pillBg ??
                scheme.primaryContainer.withValues(alpha: 0.7),
            fgColor: profileStyle?.pillFg ?? scheme.onPrimaryContainer,
            accentColor: profileStyle?.accent,
            tooltip: profileStyle == null
                ? null
                : '${profileStyle.label}: ${t.title}',
          ),
        );
      }
    }
    for (final r in widget.reservations) {
      if (formatDateKey(r.scheduledAtUtc.toLocal()) == key) {
        items.add(
          _CellPillData(
            label: r.title,
            icon: Icons.event_rounded,
            bgColor: scheme.primaryContainer.withValues(alpha: 0.7),
            fgColor: scheme.onPrimaryContainer,
          ),
        );
      }
    }

    // 할일: TodoType.todo with dueAtUtc on day
    for (final t in widget.todos) {
      if (t.type == TodoType.todo &&
          t.dueAtUtc != null &&
          formatDateKey(t.dueAtUtc!.toLocal()) == key) {
        items.add(
          _CellPillData(
            label: t.title,
            icon: Icons.task_alt,
            bgColor: scheme.secondaryContainer.withValues(alpha: 0.8),
            fgColor: scheme.onSecondaryContainer,
          ),
        );
      }
    }

    // 루틴: TodoType.habit
    final completedHabitIds = widget.habitLogs
        .where((l) => l.isCompleted && l.dateKey == key)
        .map((l) => l.todoScheduleId)
        .toSet();
    for (final t in widget.todos) {
      if (t.type != TodoType.habit) continue;
      final isCompletedOnDay = completedHabitIds.contains(t.id);
      final isDueOnDay =
          t.dueAtUtc != null && formatDateKey(t.dueAtUtc!.toLocal()) == key;
      if (isCompletedOnDay) {
        items.add(
          _CellPillData(
            label: t.title,
            icon: Icons.loop_rounded,
            bgColor: successColor.withValues(alpha: 0.18),
            fgColor: successColor,
          ),
        );
      } else if (isToday || isSelected || widget.isWeekly || isDueOnDay) {
        items.add(
          _CellPillData(
            label: t.title,
            icon: Icons.loop_rounded,
            bgColor: scheme.tertiaryContainer.withValues(alpha: 0.75),
            fgColor: scheme.onTertiaryContainer,
          ),
        );
      }
    }

    return items;
  }

  List<DateTime> _buildVisibleDays() {
    if (widget.isWeekly) {
      final startOfWeek = widget.selectedDate.subtract(
        Duration(days: widget.selectedDate.weekday % 7),
      );
      return List.generate(7, (i) => startOfWeek.add(Duration(days: i)));
    }
    final first = DateTime(
      widget.focusedMonth.year,
      widget.focusedMonth.month,
      1,
    );
    final leading = first.weekday % 7;
    final daysInMonth = DateTime(
      widget.focusedMonth.year,
      widget.focusedMonth.month + 1,
      0,
    ).day;
    final weekCount = ((leading + daysInMonth) / 7).ceil();
    final start = first.subtract(Duration(days: leading));
    return List.generate(weekCount * 7, (i) => start.add(Duration(days: i)));
  }
}

class _BorderedChevronButton extends StatelessWidget {
  const _BorderedChevronButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(TdayRadius.sm),
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _CellPillData {
  const _CellPillData({
    required this.label,
    required this.icon,
    required this.bgColor,
    required this.fgColor,
    this.accentColor,
    this.tooltip,
  });

  final String label;
  final IconData icon;
  final Color bgColor;
  final Color fgColor;
  final Color? accentColor;
  final String? tooltip;
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    required this.day,
    required this.isDesktop,
    required this.isWeekly,
    required this.isToday,
    required this.isSelected,
    required this.isCurrentMonth,
    required this.hasExpense,
    this.hasMissingDiary = false,
    this.isCheckedMissingDiary = false,
    this.hasWrittenDiary = false,
    required this.pills,
    required this.onTap,
  });

  final DateTime day;
  final bool isDesktop;
  final bool isWeekly;
  final bool isToday;
  final bool isSelected;
  final bool isCurrentMonth;
  final bool hasExpense;
  final bool hasMissingDiary;
  final bool isCheckedMissingDiary;
  final bool hasWrittenDiary;
  final List<_CellPillData> pills;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isCompactMobile = MediaQuery.sizeOf(context).width < 400;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.35);
    final cellHeight = (isDesktop ? 104.0 : 78.0) * textScale;
    const maxPills = 2;
    final visiblePills = pills.take(maxPills).toList();
    final overflowCount = pills.length - visiblePills.length;
    final todayCircleSize = isCompactMobile ? 22.0 : 26.0;
    final showDiaryMissing = isCheckedMissingDiary || hasMissingDiary;
    final showDiaryWritten = !showDiaryMissing && hasWrittenDiary;
    final hasTrailing =
        overflowCount > 0 || hasExpense || showDiaryMissing || showDiaryWritten;

    final dayNumberStyle = isDesktop
        ? tt.titleLarge
              ?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: isToday && !isSelected
                    ? scheme.primary
                    : isCurrentMonth
                    ? scheme.onSurface
                    : scheme.outline,
              )
              .tabular
        : tt.titleMedium
              ?.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: isToday
                    ? scheme.onPrimary
                    : isCurrentMonth
                    ? scheme.onSurface
                    : scheme.outline,
              )
              .tabular;

    return InkWell(
      onTap: onTap,
      child: Container(
        height: cellHeight,
        padding: EdgeInsets.all(
          isDesktop ? TdaySpace.s8 : (isCompactMobile ? 2.0 : 3.0),
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? scheme.primaryContainer.withValues(alpha: 0.08)
              : isToday
              ? scheme.primaryContainer.withValues(alpha: 0.04)
              : null,
          border: Border.all(
            color: isSelected ? scheme.primary : scheme.outlineVariant,
            width: isSelected ? 1.5 : 0.5,
          ),
        ),
        child: ClipRect(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (isToday && !isDesktop)
                    Container(
                      width: todayCircleSize,
                      height: todayCircleSize,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${day.day}',
                          style: dayNumberStyle,
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${day.day}',
                              style: dayNumberStyle,
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (hasTrailing)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (showDiaryMissing)
                          Tooltip(
                            message: '일기 미작성 — 클릭하여 체크·작성',
                            child: Container(
                              margin: const EdgeInsets.only(right: 3),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: isCheckedMissingDiary
                                    ? scheme.primary.withValues(alpha: 0.16)
                                    : (Theme.of(context)
                                              .extension<TdayColors>()
                                              ?.coral ??
                                          scheme.tertiaryContainer),
                                borderRadius: BorderRadius.circular(
                                  TdayRadius.xs,
                                ),
                              ),
                              child: Text(
                                isCheckedMissingDiary ? '✓ 미작성' : '미작성',
                                style: tt.labelSmall?.copyWith(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: isCheckedMissingDiary
                                      ? scheme.primary
                                      : (Theme.of(context)
                                                .extension<TdayColors>()
                                                ?.onPastel ??
                                            scheme.onTertiaryContainer),
                                ),
                              ),
                            ),
                          )
                        else if (showDiaryWritten)
                          Padding(
                            padding: const EdgeInsets.only(right: 3),
                            child: Tooltip(
                              message: '일기 작성됨',
                              child: Icon(
                                Icons.auto_stories_rounded,
                                size: 12,
                                color:
                                    Theme.of(context)
                                        .extension<TdayColors>()
                                        ?.success ??
                                    scheme.tertiary,
                              ),
                            ),
                          ),
                        if (overflowCount > 0 && !isCompactMobile)
                          Padding(
                            padding: const EdgeInsets.only(right: 2),
                            child: Text(
                              isDesktop
                                  ? '+$overflowCount개'
                                  : '+$overflowCount',
                              style: tt.labelSmall?.tabular.copyWith(
                                fontSize: isDesktop ? 10 : 8.5,
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (hasExpense) _Dot(color: scheme.primary),
                      ],
                    ),
                ],
              ),
              if (visiblePills.isNotEmpty) const SizedBox(height: 3),
              for (final pill in visiblePills)
                _buildPillWidget(context, pill, tt),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPillWidget(
    BuildContext context,
    _CellPillData pill,
    TextTheme tt,
  ) {
    final container = Container(
      margin: const EdgeInsets.only(bottom: 3),
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 6 : 3,
        vertical: isDesktop ? 3 : 1,
      ),
      decoration: BoxDecoration(
        color: pill.bgColor,
        borderRadius: BorderRadius.circular(TdayRadius.xs),
      ),
      child: Row(
        children: [
          if (!isDesktop && pill.accentColor != null) ...[
            Container(
              width: 3,
              height: 10,
              decoration: BoxDecoration(
                color: pill.accentColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 3),
          ],
          Expanded(
            child: Text(
              pill.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelSmall?.copyWith(
                fontSize: isDesktop ? 11 : 10,
                color: pill.fgColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    if (isDesktop && pill.tooltip != null) {
      return Tooltip(message: pill.tooltip!, child: container);
    }
    return container;
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5,
      height: 5,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Legend for calendar pill & dot indicators.
class CalendarLegendRow extends StatelessWidget {
  const CalendarLegendRow({
    super.key,
    this.profileStyles = const [],
    this.compactDotsOnly = false,
    this.showDiaryLegend = false,
    this.onTapManageProfiles,
  });

  final List<CalendarProfileColorStyle> profileStyles;
  final bool compactDotsOnly;
  final bool showDiaryLegend;
  final VoidCallback? onTapManageProfiles;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final successColor =
        Theme.of(context).extension<TdayColors>()?.success ?? scheme.tertiary;
    if (compactDotsOnly) {
      return Wrap(
        spacing: TdaySpace.s16,
        runSpacing: TdaySpace.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (profileStyles.isEmpty)
            _InlineDotLegend(
              color: scheme.onSurfaceVariant,
              label: '기본 캘린더',
              tt: tt,
              textColor: scheme.onSurfaceVariant,
            )
          else
            for (final style in profileStyles.take(4))
              _InlineDotLegend(
                color: style.accent,
                label: style.label.length > 22
                    ? '${style.label.substring(0, 22)}…'
                    : style.label,
                tt: tt,
                textColor: scheme.onSurfaceVariant,
              ),
          _InlineDotLegend(
            color: successColor,
            label: '루틴 달성',
            tt: tt,
            textColor: scheme.onSurfaceVariant,
          ),
          _InlineDotLegend(
            color: scheme.primary,
            label: '지출',
            tt: tt,
            textColor: scheme.onSurfaceVariant,
          ),
          if (showDiaryLegend) ...[
            _InlineDotLegend(
              color:
                  Theme.of(context).extension<TdayColors>()?.coral ??
                  scheme.tertiary,
              label: '일기 미작성',
              tt: tt,
              textColor: scheme.onSurfaceVariant,
            ),
            _InlineDotLegend(
              color: successColor,
              label: '일기 완료',
              tt: tt,
              textColor: scheme.onSurfaceVariant,
            ),
          ],
        ],
      );
    }
    return Wrap(
      spacing: TdaySpace.s12,
      runSpacing: TdaySpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (profileStyles.isEmpty)
          _LegendChip(
            color: scheme.primaryContainer,
            fgColor: scheme.onPrimaryContainer,
            icon: Icons.event_rounded,
            label: '예정',
            tt: tt,
          )
        else
          for (final style in profileStyles)
            InkWell(
              onTap: onTapManageProfiles,
              borderRadius: BorderRadius.circular(TdayRadius.xs),
              child: _ProfileLegendChip(style: style, tt: tt),
            ),
        if (onTapManageProfiles != null)
          InkWell(
            onTap: onTapManageProfiles,
            borderRadius: BorderRadius.circular(TdayRadius.xs),
            child: _LegendChip(
              color: scheme.surfaceContainerHigh,
              fgColor: scheme.primary,
              icon: Icons.tune_rounded,
              label: '프로필 설정',
              tt: tt,
            ),
          ),
        _LegendChip(
          color: scheme.secondaryContainer,
          fgColor: scheme.onSecondaryContainer,
          icon: Icons.task_alt,
          label: '할일',
          tt: tt,
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Dot(color: successColor),
            const SizedBox(width: TdaySpace.s4),
            Text('루틴 달성', style: tt.labelSmall),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Dot(color: scheme.primary),
            const SizedBox(width: TdaySpace.s4),
            Text('지출', style: tt.labelSmall),
          ],
        ),
      ],
    );
  }
}

class _InlineDotLegend extends StatelessWidget {
  const _InlineDotLegend({
    required this.color,
    required this.label,
    required this.tt,
    required this.textColor,
  });

  final Color color;
  final String label;
  final TextTheme tt;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: tt.labelSmall?.copyWith(
            color: textColor,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _ProfileLegendChip extends StatelessWidget {
  const _ProfileLegendChip({required this.style, required this.tt});

  final CalendarProfileColorStyle style;
  final TextTheme tt;

  @override
  Widget build(BuildContext context) {
    final shortLabel = style.label.length > 18
        ? '${style.label.substring(0, 18)}…'
        : style.label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: style.pillBg,
        borderRadius: BorderRadius.circular(TdayRadius.xs),
        border: Border.all(
          color: style.accent.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: style.accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            shortLabel,
            style: tt.labelSmall?.copyWith(
              color: style.pillFg,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({
    required this.color,
    required this.fgColor,
    required this.icon,
    required this.label,
    required this.tt,
  });

  final Color color;
  final Color fgColor;
  final IconData icon;
  final String label;
  final TextTheme tt;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(TdayRadius.xs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: fgColor),
          const SizedBox(width: 3),
          Text(
            label,
            style: tt.labelSmall?.copyWith(
              color: fgColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Detail panel with Todo | Schedule | Habit tabs.
class CalendarDetailPanel extends StatelessWidget {
  const CalendarDetailPanel({
    super.key,
    required this.store,
    required this.selectedTab,
    required this.selectedDate,
    required this.reservations,
    required this.reminderEnabled,
    required this.onTabChanged,
    required this.onToggleReminder,
    required this.onApproveReservation,
    required this.onConvertToActivity,
    this.nowLocal,
    this.profileColors = const {},
    this.onAddItem,
    this.onEditItem,
    this.scrollableBody = false,
  });

  final TdayStore store;
  final CalendarDetailTab selectedTab;
  final DateTime selectedDate;
  final List<Reservation> reservations;
  final Map<String, bool> reminderEnabled;
  final ValueChanged<CalendarDetailTab> onTabChanged;
  final void Function(String id, bool enabled) onToggleReminder;
  final ValueChanged<Reservation> onApproveReservation;
  final ValueChanged<TodoSchedule> onConvertToActivity;
  final DateTime? nowLocal;
  final Map<String, CalendarProfileColorStyle> profileColors;
  final VoidCallback? onAddItem;
  final ValueChanged<TodoSchedule>? onEditItem;
  final bool scrollableBody;

  @override
  Widget build(BuildContext context) {
    final tabBody = selectedTab == CalendarDetailTab.todo
        ? _TodoTabList(
            store: store,
            todos: store.todos.where((t) => t.type == TodoType.todo).toList(),
            onToggle: store.toggleTodo,
            onConvertToActivity: onConvertToActivity,
            onEdit: onEditItem,
          )
        : selectedTab == CalendarDetailTab.schedule
        ? _ScheduleTabList(
            store: store,
            nowLocal: nowLocal ?? DateTime.now(),
            schedules: store.todos
                .where(
                  (t) =>
                      t.type == TodoType.schedule &&
                      store.isCalendarProfileVisible(t.externalCalendarId),
                )
                .toList(),
            reservations: reservations,
            profileColors: profileColors,
            onApproveReservation: onApproveReservation,
            onEdit: onEditItem,
          )
        : _HabitTabList(
            store: store,
            selectedDate: selectedDate,
            habits: store.todos.where((t) => t.type == TodoType.habit).toList(),
            onConvertToActivity: onConvertToActivity,
            onEdit: onEditItem,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CalendarPillTabBar(selectedTab: selectedTab, onChanged: onTabChanged),
        const SizedBox(height: TdaySpace.s12),
        if (scrollableBody)
          Expanded(
            child: Scrollbar(child: SingleChildScrollView(child: tabBody)),
          )
        else
          TdaySwipeTabView(
            selectedIndex: selectedTab.index,
            tabCount: CalendarDetailTab.values.length,
            onSelectIndex: (idx) => onTabChanged(CalendarDetailTab.values[idx]),
            child: KeyedSubtree(
              key: ValueKey('calendar_detail_tab_${selectedTab.name}'),
              child: tabBody,
            ),
          ),
      ],
    );
  }
}

class _TodoTabList extends StatelessWidget {
  const _TodoTabList({
    required this.store,
    required this.todos,
    required this.onToggle,
    required this.onConvertToActivity,
    this.onEdit,
  });

  final TdayStore store;
  final List<TodoSchedule> todos;
  final ValueChanged<String> onToggle;
  final ValueChanged<TodoSchedule> onConvertToActivity;
  final ValueChanged<TodoSchedule>? onEdit;

  @override
  Widget build(BuildContext context) {
    final bundled = buildDeduplicatedTodoList(
      todos: todos,
      nowLocal: DateTime.now().toLocal(),
    );
    if (bundled.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: Center(child: Text('등록된 할일이 없습니다.')),
        ),
      );
    }
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < bundled.length; i++) ...[
          if (i > 0) const SizedBox(height: TdaySpace.s8),
          Container(
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(TdayRadius.lg),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(TdayRadius.lg),
              onTap: onEdit == null
                  ? null
                  : () => onEdit!(bundled[i].primaryItem),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: TdaySpace.s12,
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: bundled[i].primaryItem.isCompleted,
                      onChanged: (_) => onToggle(bundled[i].primaryItem.id),
                    ),
                    const SizedBox(width: TdaySpace.s4),
                    _CategoryOrTypeAvatar(
                      store: store,
                      categoryId: bundled[i].primaryItem.categoryId,
                      title: bundled[i].title,
                      fallbackIcon: bundled[i].keyword.icon,
                    ),
                    const SizedBox(width: TdaySpace.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  bundled[i].title,
                                  style: tt.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    decoration:
                                        bundled[i].primaryItem.isCompleted
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (bundled[i].badgeText != null) ...[
                                const SizedBox(width: TdaySpace.s4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tday.sky,
                                    borderRadius: BorderRadius.circular(
                                      TdayRadius.xs,
                                    ),
                                  ),
                                  child: Text(
                                    bundled[i].badgeText!,
                                    style: tt.labelSmall?.tabular.copyWith(
                                      color: tday.onPastel,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            bundled[i].subtitle,
                            style: tt.bodySmall?.tabular.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    if (bundled[i].primaryItem.isCompleted)
                      InkWell(
                        onTap: () =>
                            onConvertToActivity(bundled[i].primaryItem),
                        borderRadius: BorderRadius.circular(TdayRadius.md),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TdaySpace.s12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: cs.secondaryContainer,
                            borderRadius: BorderRadius.circular(TdayRadius.md),
                          ),
                          child: Text(
                            '완료됨',
                            style: tt.labelSmall?.copyWith(
                              color: tday.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      )
                    else
                      InkWell(
                        onTap: () =>
                            onConvertToActivity(bundled[i].primaryItem),
                        borderRadius: BorderRadius.circular(TdayRadius.sm),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TdaySpace.s12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: tday.sky,
                            borderRadius: BorderRadius.circular(TdayRadius.sm),
                          ),
                          child: Text(
                            '일과 전환',
                            style: tt.labelSmall?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ScheduleTabList extends StatefulWidget {
  const _ScheduleTabList({
    required this.store,
    required this.nowLocal,
    required this.schedules,
    required this.reservations,
    required this.profileColors,
    required this.onApproveReservation,
    this.onEdit,
  });

  final TdayStore store;
  final DateTime nowLocal;
  final List<TodoSchedule> schedules;
  final List<Reservation> reservations;
  final Map<String, CalendarProfileColorStyle> profileColors;
  final ValueChanged<Reservation> onApproveReservation;
  final ValueChanged<TodoSchedule>? onEdit;

  @override
  State<_ScheduleTabList> createState() => _ScheduleTabListState();
}

class _ScheduleTabListState extends State<_ScheduleTabList> {
  ScheduleFilterConfig _filterConfig = const ScheduleFilterConfig();
  final Set<String> _collapsedProfileKeys = {};
  final Set<String> _expandedSeriesKeys = {};

  String? _resolvePrimaryCalendarId() {
    for (final entry in widget.profileColors.entries) {
      if (entry.value.isPrimary && entry.key != 'primary') {
        return entry.key;
      }
    }
    for (final cal in widget.store.knownGoogleCalendars) {
      if (cal.primary) return cal.id;
    }
    return null;
  }

  Set<String> _selectedKnownProfileKeys(String? primaryCalendarId) {
    final known = widget.store.knownGoogleCalendars;
    final selected = widget.store.selectedGoogleCalendarIds;
    final keys = <String>{};
    for (final cal in known) {
      final isSelected =
          selected.isEmpty ||
          selected.contains(cal.id) ||
          (cal.primary && selected.contains('primary'));
      if (isSelected) {
        keys.add(
          cal.id == 'primary' && primaryCalendarId != null
              ? primaryCalendarId
              : cal.id,
        );
      }
    }
    return keys;
  }

  List<ScheduleFilterProfileOption> _buildProfileOptions({
    required List<ScheduleSeriesGroup> allGroups,
    required List<Reservation> upcomingReservations,
    required ColorScheme scheme,
    required String? primaryCalendarId,
    required Set<String> selectedProfileKeys,
  }) {
    final counts = <String, int>{for (final key in selectedProfileKeys) key: 0};
    for (final g in allGroups) {
      counts[g.profileKey] = (counts[g.profileKey] ?? 0) + 1;
    }
    if (upcomingReservations.isNotEmpty) {
      counts[kLocalScheduleProfileKey] =
          (counts[kLocalScheduleProfileKey] ?? 0) + upcomingReservations.length;
    }

    final options = <ScheduleFilterProfileOption>[];
    for (final entry in counts.entries) {
      final key = entry.key;
      final style = key == kLocalScheduleProfileKey
          ? null
          : widget.profileColors[key];
      final isPrimary =
          style?.isPrimary == true ||
          (primaryCalendarId != null && key == primaryCalendarId);
      final label = key == kLocalScheduleProfileKey
          ? 'Tday 로컬 · 예약'
          : (style?.label ?? (key == 'primary' ? '기본 캘린더' : key));
      options.add((
        key: key,
        label: label,
        accent: style?.accent ?? scheme.outline,
        isPrimary: isPrimary,
        count: entry.value,
      ));
    }
    options.sort((a, b) {
      if (a.isPrimary != b.isPrimary) return a.isPrimary ? -1 : 1;
      if (a.key == kLocalScheduleProfileKey &&
          b.key != kLocalScheduleProfileKey) {
        return 1;
      }
      if (b.key == kLocalScheduleProfileKey &&
          a.key != kLocalScheduleProfileKey) {
        return -1;
      }
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
    return options;
  }

  Future<void> _openFilterDialog({
    required List<ScheduleFilterProfileOption> availableProfiles,
    required Map<ScheduleDetailCategory, int> categoryCounts,
    required List<ScheduleSeriesGroup> allGroups,
    required List<Reservation> upcomingReservations,
    required String? primaryCalendarId,
  }) async {
    final next = await showScheduleFilterDialog(
      context,
      initialConfig: _filterConfig,
      availableProfiles: availableProfiles,
      categoryCounts: categoryCounts,
      allGroups: allGroups,
      upcomingReservations: upcomingReservations,
      profileColors: widget.profileColors,
      primaryCalendarId: primaryCalendarId,
    );
    if (next != null && mounted) {
      setState(() => _filterConfig = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final primaryCalendarId = _resolvePrimaryCalendarId();
    final calendarSummaries = <String, String>{
      for (final entry in widget.profileColors.entries)
        entry.key: entry.value.label,
    };

    final allGroups = buildScheduleSeriesGroups(
      allSchedules: widget.schedules,
      nowLocal: widget.nowLocal,
      calendarSummariesById: calendarSummaries,
      primaryCalendarId: primaryCalendarId,
      filter: ScheduleFilterKind.all,
      sortOrder: _filterConfig.sortOrder,
    );
    final upcomingReservations = widget.reservations
        .where((r) => isUpcomingReservation(r, widget.nowLocal))
        .toList();
    final selectedProfileKeys = _selectedKnownProfileKeys(primaryCalendarId);

    if (allGroups.isEmpty &&
        upcomingReservations.isEmpty &&
        selectedProfileKeys.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: Center(child: Text('예정된 일정이 없습니다.')),
        ),
      );
    }

    final sections = buildProfileScheduleSections(
      allGroups: allGroups,
      upcomingReservations: upcomingReservations,
      profileColors: widget.profileColors,
      filterConfig: _filterConfig,
      primaryCalendarId: primaryCalendarId,
      selectedProfileKeys: selectedProfileKeys,
    );
    final availableProfiles = _buildProfileOptions(
      allGroups: allGroups,
      upcomingReservations: upcomingReservations,
      scheme: scheme,
      primaryCalendarId: primaryCalendarId,
      selectedProfileKeys: selectedProfileKeys,
    );
    final categoryCounts = computeScheduleCategoryCounts(
      groups: allGroups,
      reservations: upcomingReservations,
    );
    final visibleTotal = sections.fold<int>(0, (sum, s) => sum + s.totalCount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: TdaySpace.s8,
          runSpacing: TdaySpace.s8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _filterConfig.isDefault
                  ? '프로필 ${sections.length}개 · 예정 $visibleTotal건'
                  : '필터 적용 · $visibleTotal건',
              style: tt.labelMedium?.tabular.copyWith(
                color: _filterConfig.isDefault
                    ? scheme.onSurfaceVariant
                    : scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_filterConfig.isDefault) ...[
                  TextButton(
                    key: const ValueKey('schedule_filter_inline_reset_button'),
                    onPressed: () => setState(
                      () => _filterConfig = const ScheduleFilterConfig(),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('초기화'),
                  ),
                  const SizedBox(width: TdaySpace.s4),
                ],
                _filterConfig.isDefault
                    ? OutlinedButton.icon(
                        key: const ValueKey('schedule_filter_dialog_button'),
                        onPressed: () => _openFilterDialog(
                          availableProfiles: availableProfiles,
                          categoryCounts: categoryCounts,
                          allGroups: allGroups,
                          upcomingReservations: upcomingReservations,
                          primaryCalendarId: primaryCalendarId,
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TdaySpace.s12,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.tune_rounded, size: 15),
                        label: const Text('필터 · 정렬'),
                      )
                    : FilledButton.tonalIcon(
                        key: const ValueKey('schedule_filter_dialog_button'),
                        onPressed: () => _openFilterDialog(
                          availableProfiles: availableProfiles,
                          categoryCounts: categoryCounts,
                          allGroups: allGroups,
                          upcomingReservations: upcomingReservations,
                          primaryCalendarId: primaryCalendarId,
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TdaySpace.s12,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.tune_rounded, size: 15),
                        label: Text(
                          '필터 · 정렬 (${_filterConfig.activeBadgeCount})',
                        ),
                      ),
              ],
            ),
          ],
        ),
        const SizedBox(height: TdaySpace.s8),
        if (sections.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TdaySpace.s24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('선택한 필터 조건에 맞는 예정이 없습니다.'),
                  const SizedBox(height: TdaySpace.s8),
                  TextButton(
                    onPressed: () => setState(
                      () => _filterConfig = const ScheduleFilterConfig(),
                    ),
                    child: const Text('필터 초기화'),
                  ),
                ],
              ),
            ),
          )
        else ...[
          for (var i = 0; i < sections.length; i++) ...[
            if (i > 0) const SizedBox(height: TdaySpace.s8),
            _buildProfileSectionCard(
              context,
              section: sections[i],
              scheme: scheme,
              tt: tt,
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildProfileSectionCard(
    BuildContext context, {
    required ProfileScheduleSection section,
    required ColorScheme scheme,
    required TextTheme tt,
  }) {
    final isCollapsed = _collapsedProfileKeys.contains(section.profileKey);
    final accent = section.accentColor ?? scheme.primary;
    return Card(
      key: ValueKey('schedule_profile_section_${section.profileKey}'),
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() {
              if (isCollapsed) {
                _collapsedProfileKeys.remove(section.profileKey);
              } else {
                _collapsedProfileKeys.add(section.profileKey);
              }
            }),
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(TdayRadius.md),
              bottom: Radius.circular(isCollapsed ? TdayRadius.md : 0),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s12,
                vertical: TdaySpace.s8,
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: Text(
                      section.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (section.isPrimary) ...[
                    const SizedBox(width: TdaySpace.s4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(TdayRadius.xs),
                      ),
                      child: Text(
                        '기본',
                        style: tt.labelSmall?.copyWith(
                          color: scheme.onSecondaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: TdaySpace.s4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(TdayRadius.sm),
                    ),
                    child: Text(
                      '${section.totalCount}건',
                      style: tt.labelSmall?.tabular.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s4),
                  Icon(
                    isCollapsed
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_up_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (!isCollapsed) ...[
            const Divider(height: 1),
            if (section.totalCount == 0)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: TdaySpace.s12,
                ),
                child: Text(
                  '예정된 일정이 없습니다.',
                  style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              )
            else ...[
              for (var i = 0; i < section.groups.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _buildSeriesTile(context, section.groups[i], scheme, tt),
              ],
              for (var i = 0; i < section.reservations.length; i++) ...[
                if (section.groups.isNotEmpty || i > 0)
                  const Divider(height: 1),
                _buildReservationTile(context, section.reservations[i]),
              ],
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSeriesTile(
    BuildContext context,
    ScheduleSeriesGroup group,
    ColorScheme scheme,
    TextTheme tt,
  ) {
    final next = group.nextOccurrence;
    final profileStyle = group.calendarId == null
        ? null
        : widget.profileColors[group.calendarId!];
    final hasMultiple = group.occurrences.length > 1;
    final isExpanded = _expandedSeriesKeys.contains(group.seriesKey);
    final timeStr = formatScheduleDateTime(next);
    final logs = widget.store.changeLogs
        .where((l) => l.entityId == next.id)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          dense: true,
          onTap: widget.onEdit == null ? null : () => widget.onEdit!(next),
          leading: profileStyle != null
              ? Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: profileStyle.pillBg,
                    borderRadius: BorderRadius.circular(TdayRadius.sm),
                    border: Border.all(
                      color: profileStyle.accent.withValues(alpha: 0.35),
                      width: 0.8,
                    ),
                  ),
                  child: Icon(
                    group.category == ScheduleGroupCategory.birthday
                        ? Icons.cake_outlined
                        : Icons.event_rounded,
                    size: 16,
                    color: profileStyle.accent,
                  ),
                )
              : _CategoryOrTypeAvatar(
                  store: widget.store,
                  categoryId: next.categoryId,
                  title: group.title,
                  fallbackIcon: group.category == ScheduleGroupCategory.birthday
                      ? Icons.cake_outlined
                      : Icons.event_rounded,
                ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  group.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasMultiple) ...[
                const SizedBox(width: TdaySpace.s4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(TdayRadius.sm),
                  ),
                  child: Text(
                    '${group.occurrences.length}회',
                    style: tt.labelSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (timeStr != null)
                    Text(timeStr, style: tt.bodySmall?.tabular),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color:
                          profileStyle?.pillBg ??
                          scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(TdayRadius.xs),
                    ),
                    child: Text(
                      group.category == ScheduleGroupCategory.general &&
                              group.detailCategories.isNotEmpty
                          ? group.detailCategories.first.label
                          : group.category.label,
                      style: tt.labelSmall?.copyWith(
                        fontSize: 10,
                        color: profileStyle?.pillFg ?? scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (logs.isNotEmpty)
                InkWell(
                  onTap: () => widget.store.revertChangeLog(logs.last.id),
                  child: Text(
                    '${logs.last.oldValue} → ${logs.last.newValue} (탭하여 되돌리기)',
                    style: tt.bodySmall?.copyWith(color: scheme.tertiary),
                  ),
                ),
            ],
          ),
          trailing: hasMultiple
              ? TextButton.icon(
                  key: ValueKey('schedule_series_expand_${group.seriesKey}'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() {
                    if (isExpanded) {
                      _expandedSeriesKeys.remove(group.seriesKey);
                    } else {
                      _expandedSeriesKeys.add(group.seriesKey);
                    }
                  }),
                  icon: Icon(
                    isExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                  ),
                  label: Text('+${group.occurrences.length - 1}건'),
                )
              : null,
        ),
        if (hasMultiple && isExpanded)
          Padding(
            padding: const EdgeInsets.only(
              left: 48,
              right: TdaySpace.s12,
              bottom: TdaySpace.s8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final occ in group.occurrences.skip(1))
                  InkWell(
                    onTap: widget.onEdit == null
                        ? null
                        : () => widget.onEdit!(occ),
                    borderRadius: BorderRadius.circular(TdayRadius.xs),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TdaySpace.s8,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.subdirectory_arrow_right_rounded,
                            size: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            formatScheduleDateTime(occ) ?? '날짜 미정',
                            style: tt.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant)
                                .tabular,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildReservationTile(BuildContext context, Reservation reservation) {
    return ListTile(
      title: Row(
        children: [
          Expanded(child: Text(reservation.title)),
          if (reservation.sourceVersion == SourceVersion.aiDraft)
            const TdayAiBadge(sourceVersion: SourceVersion.aiDraft),
        ],
      ),
      subtitle: Text(
        '예약 알림에서 추출 · ${reservation.placeName}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: reservation.sourceVersion == SourceVersion.aiDraft
          ? FilledButton.tonal(
              onPressed: () => widget.onApproveReservation(reservation),
              child: const Text('승인'),
            )
          : null,
    );
  }
}

class _HabitTabList extends StatelessWidget {
  const _HabitTabList({
    required this.store,
    required this.selectedDate,
    required this.habits,
    required this.onConvertToActivity,
    this.onEdit,
  });

  final TdayStore store;
  final DateTime selectedDate;
  final List<TodoSchedule> habits;
  final ValueChanged<TodoSchedule> onConvertToActivity;
  final ValueChanged<TodoSchedule>? onEdit;

  @override
  Widget build(BuildContext context) {
    if (habits.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: Center(child: Text('등록된 루틴이 없습니다.')),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < habits.length; i++) ...[
          if (i > 0) const SizedBox(height: TdaySpace.s8),
          _HabitTile(
            store: store,
            habit: habits[i],
            isDoneOnDate: store.isHabitCompletedOn(habits[i].id, selectedDate),
            streakCount: store.habitStreakDays(
              habits[i].id,
              asOfLocal: selectedDate,
            ),
            monthlyRate: store.habitMonthlyRate(
              habits[i].id,
              selectedDate.year,
              selectedDate.month,
            ),
            onToggle: () =>
                store.toggleHabitForDate(habits[i].id, selectedDate),
            onConvert: () => onConvertToActivity(habits[i]),
            onEdit: onEdit == null ? null : () => onEdit!(habits[i]),
          ),
        ],
      ],
    );
  }
}

class _HabitTile extends StatelessWidget {
  const _HabitTile({
    required this.store,
    required this.habit,
    required this.isDoneOnDate,
    required this.streakCount,
    required this.monthlyRate,
    required this.onToggle,
    required this.onConvert,
    this.onEdit,
  });

  final TdayStore store;
  final TodoSchedule habit;
  final bool isDoneOnDate;
  final int streakCount;
  final double monthlyRate;
  final VoidCallback onToggle;
  final VoidCallback onConvert;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final unit = habit.targetUnit ?? '30분';
    final pct = (monthlyRate * 100).round();

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s12,
            vertical: TdaySpace.s12,
          ),
          child: Row(
            children: [
              Checkbox(value: isDoneOnDate, onChanged: (_) => onToggle()),
              const SizedBox(width: TdaySpace.s4),
              _CategoryOrTypeAvatar(
                store: store,
                categoryId: habit.categoryId,
                title: habit.title,
                fallbackIcon: Icons.loop_rounded,
              ),
              const SizedBox(width: TdaySpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      habit.title,
                      style: tt.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '월 $pct% · $unit',
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              InkWell(
                onTap: isDoneOnDate ? onConvert : onToggle,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isDoneOnDate ? tday.peach : cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                  ),
                  child: Text(
                    '$streakCount일 연속',
                    style: tt.labelSmall?.tabular.copyWith(
                      color: isDoneOnDate ? tday.onPastel : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalendarPillTabBar extends StatelessWidget {
  const _CalendarPillTabBar({
    required this.selectedTab,
    required this.onChanged,
  });

  final CalendarDetailTab selectedTab;
  final ValueChanged<CalendarDetailTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return TdayPillTabBar<CalendarDetailTab>(
      items: const [
        TdayPillTabItem(value: CalendarDetailTab.todo, label: '할 일'),
        TdayPillTabItem(value: CalendarDetailTab.schedule, label: '예정'),
        TdayPillTabItem(value: CalendarDetailTab.habit, label: '루틴'),
      ],
      selected: selectedTab,
      onChanged: onChanged,
    );
  }
}

class _CategoryOrTypeAvatar extends StatelessWidget {
  const _CategoryOrTypeAvatar({
    required this.store,
    required this.categoryId,
    required this.title,
    required this.fallbackIcon,
  });

  final TdayStore store;
  final String? categoryId;
  final String title;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final cat = categoryId == null
        ? null
        : store.categories.where((c) => c.id == categoryId).firstOrNull;
    if (cat != null) {
      return TdayCategoryBadgeAvatar(
        tone: cat.tone,
        iconName: cat.iconName,
        categoryName: cat.name,
        size: 34,
      );
    }
    final resolvedIcon = TdayCategoryIconCatalog.resolveKey(title);
    final tone = _toneForIconKey(resolvedIcon, title);
    return TdayCategoryBadgeAvatar(
      tone: tone,
      iconName: resolvedIcon,
      categoryName: title,
      size: 34,
    );
  }

  TdayTone _toneForIconKey(String iconKey, String title) {
    return switch (iconKey) {
      'work' || 'menu_book' => TdayTone.sky,
      'finance' || 'shopping' => TdayTone.peach,
      'autorenew' || 'leisure' || 'social' => TdayTone.lavender,
      'fitness_center' || 'medical' => TdayTone.mint,
      'restaurant' || 'local_cafe' => TdayTone.pink,
      _ => const [
        TdayTone.sky,
        TdayTone.peach,
        TdayTone.lavender,
        TdayTone.mint,
      ][title.hashCode.abs() % 4],
    };
  }
}

/// Clean selected-date schedule & todo list displayed directly under the calendar grid.
class SelectedDateScheduleCard extends StatelessWidget {
  const SelectedDateScheduleCard({
    super.key,
    required this.selectedDate,
    required this.todos,
    required this.reservations,
    required this.habitLogs,
    required this.profileColors,
    required this.onAddItem,
    required this.onEditItem,
    required this.onToggleTodo,
    required this.onApproveReservation,
  });

  final DateTime selectedDate;

  static String _formatHm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  final List<TodoSchedule> todos;
  final List<Reservation> reservations;
  final List<HabitLog> habitLogs;
  final Map<String, CalendarProfileColorStyle> profileColors;
  final VoidCallback onAddItem;
  final ValueChanged<TodoSchedule> onEditItem;
  final ValueChanged<TodoSchedule> onToggleTodo;
  final ValueChanged<Reservation> onApproveReservation;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = Theme.of(context).extension<TdayColors>();
    final dateKey = formatDateKey(selectedDate);
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final weekdayKo = weekdays[selectedDate.weekday - 1];

    final entries = <_SelectedDateEntry>[];
    final completedHabitIds = habitLogs
        .where((l) => l.isCompleted && l.dateKey == dateKey)
        .map((l) => l.todoScheduleId)
        .toSet();

    for (final t in todos) {
      if (t.type == TodoType.schedule) {
        final displayDate = scheduleDisplayDate(t);
        if (displayDate != null && formatDateKey(displayDate) == dateKey) {
          final style = t.externalCalendarId == null
              ? null
              : profileColors[t.externalCalendarId!];
          entries.add(
            _SelectedDateEntry(
              title: t.title,
              timeLabel: t.isAllDay
                  ? '종일'
                  : _formatHm(t.dueAtUtc?.toLocal() ?? displayDate),
              isAllDay: t.isAllDay,
              sortAt: t.dueAtUtc?.toLocal() ?? displayDate,
              badgeLabel: style?.label ?? '예정',
              accentColor: style?.accent ?? cs.primary,
              badgeBg:
                  style?.pillBg ?? cs.primaryContainer.withValues(alpha: 0.7),
              badgeFg: style?.pillFg ?? cs.onPrimaryContainer,
              todo: t,
            ),
          );
        }
      } else if (t.type == TodoType.todo &&
          t.dueAtUtc != null &&
          formatDateKey(t.dueAtUtc!.toLocal()) == dateKey) {
        final local = t.dueAtUtc!.toLocal();
        entries.add(
          _SelectedDateEntry(
            title: t.title,
            timeLabel: _formatHm(local),
            isAllDay: false,
            sortAt: local,
            badgeLabel: '할 일',
            accentColor: cs.secondary,
            badgeBg: cs.secondaryContainer.withValues(alpha: 0.75),
            badgeFg: cs.onSecondaryContainer,
            todo: t,
            isTodoCheckable: true,
          ),
        );
      } else if (t.type == TodoType.habit) {
        final isCompletedOnDay = completedHabitIds.contains(t.id);
        final isDueOnDay =
            t.dueAtUtc != null &&
            formatDateKey(t.dueAtUtc!.toLocal()) == dateKey;
        if (isCompletedOnDay || isDueOnDay) {
          final local = t.dueAtUtc?.toLocal() ?? selectedDate;
          final success = tday?.success ?? cs.tertiary;
          entries.add(
            _SelectedDateEntry(
              title: t.title,
              timeLabel: t.dueAtUtc == null ? '루틴' : _formatHm(local),
              isAllDay: t.dueAtUtc == null,
              sortAt: local,
              badgeLabel: isCompletedOnDay ? '루틴 달성' : '루틴',
              accentColor: success,
              badgeBg: success.withValues(alpha: 0.16),
              badgeFg: success,
              todo: t,
            ),
          );
        }
      }
    }

    for (final r in reservations) {
      final local = r.scheduledAtUtc.toLocal();
      if (formatDateKey(local) == dateKey) {
        entries.add(
          _SelectedDateEntry(
            title: r.title,
            timeLabel: _formatHm(local),
            isAllDay: false,
            sortAt: local,
            badgeLabel: r.sourceVersion == SourceVersion.aiDraft
                ? 'AI 초안'
                : '예약',
            accentColor: cs.tertiary,
            badgeBg: cs.tertiaryContainer.withValues(alpha: 0.75),
            badgeFg: cs.onTertiaryContainer,
            reservation: r,
          ),
        );
      }
    }

    entries.sort((a, b) {
      if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
      return a.sortAt.compareTo(b.sortAt);
    });

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final listColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0)
            Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
          _SelectedDateEntryRow(
            entry: entries[i],
            onTap: entries[i].todo != null
                ? () => onEditItem(entries[i].todo!)
                : null,
            onToggleTodo: entries[i].todo != null
                ? () => onToggleTodo(entries[i].todo!)
                : null,
            onApproveReservation: entries[i].reservation != null
                ? () => onApproveReservation(entries[i].reservation!)
                : null,
          ),
        ],
      ],
    );
    return Card(
      key: const ValueKey('calendar_selected_date_list'),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.event_note_rounded, size: 18, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Wrap(
                    spacing: TdaySpace.s8,
                    runSpacing: TdaySpace.s4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${selectedDate.month}월 ${selectedDate.day}일 ($weekdayKo) 일정',
                        style: tt.titleSmall?.tabular.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(TdayRadius.full),
                        ),
                        child: Text(
                          '${entries.length}건',
                          style: tt.labelSmall?.tabular.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isDesktop)
                  IconButton.outlined(
                    key: const ValueKey('selected_date_add_button'),
                    onPressed: onAddItem,
                    tooltip: '일정 추가',
                    style: IconButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(TdayRadius.md),
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                  )
                else
                  TextButton.icon(
                    onPressed: onAddItem,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('일정 추가'),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.topCenter,
                children: [...previousChildren, ?currentChild],
              ),
              child: entries.isEmpty
                  ? Padding(
                      key: ValueKey('empty_$dateKey'),
                      padding: const EdgeInsets.symmetric(
                        vertical: TdaySpace.s12,
                      ),
                      child: Text(
                        '선택한 날짜에 등록된 일정이 없습니다.',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : (isDesktop
                        ? ConstrainedBox(
                            key: ValueKey('list_$dateKey'),
                            constraints: const BoxConstraints(maxHeight: 190),
                            child: Scrollbar(
                              child: SingleChildScrollView(child: listColumn),
                            ),
                          )
                        : KeyedSubtree(
                            key: ValueKey('list_$dateKey'),
                            child: listColumn,
                          )),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectedDateEntry {
  const _SelectedDateEntry({
    required this.title,
    required this.timeLabel,
    required this.isAllDay,
    required this.sortAt,
    required this.badgeLabel,
    required this.accentColor,
    required this.badgeBg,
    required this.badgeFg,
    this.todo,
    this.reservation,
    this.isTodoCheckable = false,
  });

  final String title;
  final String timeLabel;
  final bool isAllDay;
  final DateTime sortAt;
  final String badgeLabel;
  final Color accentColor;
  final Color badgeBg;
  final Color badgeFg;
  final TodoSchedule? todo;
  final Reservation? reservation;
  final bool isTodoCheckable;
}

class _SelectedDateEntryRow extends StatelessWidget {
  const _SelectedDateEntryRow({
    required this.entry,
    this.onTap,
    this.onToggleTodo,
    this.onApproveReservation,
  });

  final _SelectedDateEntry entry;
  final VoidCallback? onTap;
  final VoidCallback? onToggleTodo;
  final VoidCallback? onApproveReservation;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isDone = entry.todo?.isCompleted ?? false;
    final isDraft = entry.reservation?.sourceVersion == SourceVersion.aiDraft;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: TdaySpace.s8,
          horizontal: TdaySpace.s4,
        ),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 24,
              decoration: BoxDecoration(
                color: entry.accentColor,
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
            ),
            const SizedBox(width: TdaySpace.s12),
            SizedBox(
              width: 48,
              child: Text(
                entry.timeLabel,
                style: tt.labelMedium?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: TdaySpace.s8),
            Expanded(
              child: Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  decoration: isDone ? TextDecoration.lineThrough : null,
                  color: isDone ? cs.onSurfaceVariant : cs.onSurface,
                ),
              ),
            ),
            const SizedBox(width: TdaySpace.s8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: entry.badgeBg,
                  borderRadius: BorderRadius.circular(TdayRadius.full),
                ),
                child: Text(
                  entry.badgeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(
                    color: entry.badgeFg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (entry.isTodoCheckable && onToggleTodo != null) ...[
              const SizedBox(width: TdaySpace.s4),
              Checkbox(
                value: isDone,
                onChanged: (_) => onToggleTodo!(),
                visualDensity: VisualDensity.compact,
              ),
            ] else if (isDraft && onApproveReservation != null) ...[
              const SizedBox(width: TdaySpace.s8),
              OutlinedButton(
                onPressed: onApproveReservation,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('승인'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
