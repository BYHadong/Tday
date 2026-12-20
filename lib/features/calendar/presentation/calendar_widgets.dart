import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

enum CalendarDetailTab { todo, schedule, habit }

/// Monthly/weekly calendar header and day grid with in-cell item pills.
class CalendarMonthGrid extends StatelessWidget {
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
    this.onJumpToday,
    this.onAddItem,
  });

  final DateTime focusedMonth;
  final DateTime selectedDate;
  final DateTime today;
  final bool isWeekly;
  final List<TodoSchedule> todos;
  final List<Reservation> reservations;
  final List<HabitLog> habitLogs;
  final Set<String> routineDateKeys;
  final Set<String> expenseDateKeys;
  final ValueChanged<bool> onToggleWeekly;
  final ValueChanged<int> onChangeMonth;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback? onJumpToday;
  final VoidCallback? onAddItem;

  @override
  Widget build(BuildContext context) {
    final days = _buildVisibleDays();
    final weekdays = const ['일', '월', '화', '수', '목', '금', '토'];
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final titleStyle = (isDesktop ? tt.headlineSmall : tt.titleLarge)
        ?.copyWith(fontWeight: FontWeight.w700)
        .tabular;

    final weeks = <List<DateTime>>[];
    for (var i = 0; i < days.length; i += 7) {
      weeks.add(days.sublist(i, i + 7));
    }

    return Card(
      child: Padding(
        padding: EdgeInsets.all(isDesktop ? TdaySpace.s16 : TdaySpace.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${focusedMonth.year}년 ${focusedMonth.month}월',
                      style: titleStyle,
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    if (onJumpToday != null)
                      OutlinedButton(
                        onPressed: onJumpToday,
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
                      onPressed: () => onChangeMonth(-1),
                    ),
                    const SizedBox(width: TdaySpace.s4),
                    _BorderedChevronButton(
                      tooltip: '다음',
                      icon: Icons.chevron_right,
                      onPressed: () => onChangeMonth(1),
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: false,
                          icon: Icon(
                            Icons.calendar_view_month_outlined,
                            size: 16,
                          ),
                          label: Text('월'),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: Icon(
                            Icons.calendar_view_week_outlined,
                            size: 16,
                          ),
                          label: Text('주'),
                        ),
                      ],
                      selected: {isWeekly},
                      onSelectionChanged: (v) => onToggleWeekly(v.first),
                    ),
                    if (isDesktop && onAddItem != null) ...[
                      const SizedBox(width: TdaySpace.s12),
                      FilledButton.icon(
                        onPressed: onAddItem,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('일정·루틴 작성'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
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
            Column(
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
                            isWeekly: isWeekly,
                            isToday: formatDateKey(today) == formatDateKey(day),
                            isSelected:
                                formatDateKey(selectedDate) ==
                                formatDateKey(day),
                            isCurrentMonth: day.month == focusedMonth.month,
                            hasExpense: expenseDateKeys.contains(
                              formatDateKey(day),
                            ),
                            pills: _buildPillsForDay(
                              context,
                              day: day,
                              isSelected:
                                  formatDateKey(selectedDate) ==
                                  formatDateKey(day),
                              isToday:
                                  formatDateKey(today) == formatDateKey(day),
                            ),
                            onTap: () => onSelectDate(day),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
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
    for (final t in todos) {
      if (t.type == TodoType.schedule &&
          t.dueAtUtc != null &&
          formatDateKey(t.dueAtUtc!.toLocal()) == key) {
        items.add(
          _CellPillData(
            label: t.title,
            icon: Icons.event_rounded,
            bgColor: scheme.primaryContainer.withValues(alpha: 0.7),
            fgColor: scheme.onPrimaryContainer,
          ),
        );
      }
    }
    for (final r in reservations) {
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
    for (final t in todos) {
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
    final completedHabitIds = habitLogs
        .where((l) => l.isCompleted && l.dateKey == key)
        .map((l) => l.todoScheduleId)
        .toSet();
    for (final t in todos) {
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
      } else if (isToday || isSelected || isWeekly || isDueOnDay) {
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
    if (isWeekly) {
      final startOfWeek = selectedDate.subtract(
        Duration(days: selectedDate.weekday % 7),
      );
      return List.generate(7, (i) => startOfWeek.add(Duration(days: i)));
    }
    final first = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final leading = first.weekday % 7;
    final daysInMonth = DateTime(
      focusedMonth.year,
      focusedMonth.month + 1,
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
  });

  final String label;
  final IconData icon;
  final Color bgColor;
  final Color fgColor;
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
  final List<_CellPillData> pills;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final minHeight = isDesktop
        ? (isWeekly ? 180.0 : 110.0)
        : (isWeekly ? 120.0 : 74.0);
    final maxPills = isDesktop ? 3 : 2;
    final visiblePills = pills.take(maxPills).toList();
    final overflowCount = pills.length - visiblePills.length;

    final dayNumberStyle = isDesktop
        ? tt.titleLarge
              ?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: isToday
                    ? scheme.onPrimary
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
        constraints: BoxConstraints(minHeight: minHeight),
        padding: EdgeInsets.all(isDesktop ? TdaySpace.s4 : 3),
        decoration: BoxDecoration(
          color: isSelected
              ? scheme.primaryContainer.withValues(alpha: 0.22)
              : isToday
              ? scheme.primaryContainer.withValues(alpha: 0.08)
              : null,
          border: Border.all(
            color: isSelected ? scheme.primary : scheme.outlineVariant,
            width: isSelected ? 2 : 0.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (isToday)
                  Container(
                    width: isDesktop ? 32 : 26,
                    height: isDesktop ? 32 : 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('${day.day}', style: dayNumberStyle),
                    ),
                  )
                else
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        '${day.day}',
                        style: dayNumberStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                if (hasExpense) ...[
                  const SizedBox(width: 2),
                  isDesktop
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(TdayRadius.xs),
                          ),
                          child: Text(
                            '지출',
                            style: tt.labelSmall?.copyWith(
                              fontSize: 10,
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : _Dot(color: scheme.primary),
                ],
              ],
            ),
            if (visiblePills.isNotEmpty) const SizedBox(height: 3),
            for (final pill in visiblePills) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 2),
                padding: EdgeInsets.symmetric(
                  horizontal: isDesktop ? 5 : 3,
                  vertical: isDesktop ? 2 : 1,
                ),
                decoration: BoxDecoration(
                  color: pill.bgColor,
                  borderRadius: BorderRadius.circular(TdayRadius.xs),
                ),
                child: Row(
                  children: [
                    if (isDesktop) ...[
                      Icon(pill.icon, size: 11, color: pill.fgColor),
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
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (overflowCount > 0 && isDesktop)
              Text(
                '+$overflowCount개',
                style: tt.labelSmall?.copyWith(
                  fontSize: 10,
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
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
  const CalendarLegendRow({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final successColor =
        Theme.of(context).extension<TdayColors>()?.success ?? scheme.tertiary;
    return Wrap(
      spacing: TdaySpace.s12,
      runSpacing: TdaySpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _LegendChip(
          color: scheme.primaryContainer,
          fgColor: scheme.onPrimaryContainer,
          icon: Icons.event_rounded,
          label: '예정',
          tt: tt,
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
    this.onAddItem,
    this.onEditItem,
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
  final VoidCallback? onAddItem;
  final ValueChanged<TodoSchedule>? onEditItem;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SegmentedButton<CalendarDetailTab>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: CalendarDetailTab.todo,
                    label: Text('할일'),
                  ),
                  ButtonSegment(
                    value: CalendarDetailTab.schedule,
                    label: Text('예정'),
                  ),
                  ButtonSegment(
                    value: CalendarDetailTab.habit,
                    label: Text('루틴'),
                  ),
                ],
                selected: {selectedTab},
                onSelectionChanged: (v) => onTabChanged(v.first),
              ),
            ),
            if (onAddItem != null) ...[
              const SizedBox(width: TdaySpace.s8),
              IconButton.filledTonal(
                tooltip: '항목 추가',
                onPressed: onAddItem,
                icon: const Icon(Icons.add),
              ),
            ],
          ],
        ),
        const SizedBox(height: TdaySpace.s12),
        if (selectedTab == CalendarDetailTab.todo)
          _TodoTabList(
            store: store,
            todos: store.todos.where((t) => t.type == TodoType.todo).toList(),
            onToggle: store.toggleTodo,
            onConvertToActivity: onConvertToActivity,
            onEdit: onEditItem,
          )
        else if (selectedTab == CalendarDetailTab.schedule)
          _ScheduleTabList(
            store: store,
            schedules: store.todos
                .where((t) => t.type == TodoType.schedule)
                .toList(),
            reservations: reservations,
            reminderEnabled: reminderEnabled,
            onToggleReminder: onToggleReminder,
            onApproveReservation: onApproveReservation,
            onEdit: onEditItem,
          )
        else
          _HabitTabList(
            store: store,
            selectedDate: selectedDate,
            habits: store.todos.where((t) => t.type == TodoType.habit).toList(),
            onConvertToActivity: onConvertToActivity,
            onEdit: onEditItem,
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
    if (todos.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: Center(child: Text('등록된 할일이 없습니다.')),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          for (var i = 0; i < todos.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            CheckboxListTile(
              value: todos[i].isCompleted,
              onChanged: (_) => onToggle(todos[i].id),
              title: GestureDetector(
                onTap: onEdit == null ? null : () => onEdit!(todos[i]),
                child: Row(
                  children: [
                    _CategoryOrTypeAvatar(
                      store: store,
                      categoryId: todos[i].categoryId,
                      fallbackIcon: Icons.task_alt,
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    Expanded(child: Text(todos[i].title)),
                  ],
                ),
              ),
              subtitle: todos[i].dueAtUtc != null
                  ? Text(
                      _formatDue(todos[i].dueAtUtc!),
                      style: Theme.of(context).textTheme.bodySmall?.tabular,
                    )
                  : null,
              secondary: todos[i].isCompleted
                  ? TextButton(
                      onPressed: () => onConvertToActivity(todos[i]),
                      child: const Text('일과 전환'),
                    )
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  String _formatDue(DateTime utc) {
    final l = utc.toLocal();
    return '${l.month}.${l.day} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

class _ScheduleTabList extends StatelessWidget {
  const _ScheduleTabList({
    required this.store,
    required this.schedules,
    required this.reservations,
    required this.reminderEnabled,
    required this.onToggleReminder,
    required this.onApproveReservation,
    this.onEdit,
  });

  final TdayStore store;
  final List<TodoSchedule> schedules;
  final List<Reservation> reservations;
  final Map<String, bool> reminderEnabled;
  final void Function(String id, bool enabled) onToggleReminder;
  final ValueChanged<Reservation> onApproveReservation;
  final ValueChanged<TodoSchedule>? onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (schedules.isEmpty && reservations.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: Center(child: Text('예정된 일정이 없습니다.')),
        ),
      );
    }

    return Card(
      child: Column(
        children: [
          for (final s in schedules) ...[
            ListTile(
              onTap: onEdit == null ? null : () => onEdit!(s),
              leading: _CategoryOrTypeAvatar(
                store: store,
                categoryId: s.categoryId,
                fallbackIcon: Icons.event_rounded,
              ),
              title: Text(s.title),
              subtitle: _buildScheduleSubtitle(context, s, scheme),
              trailing: Switch(
                value: reminderEnabled[s.id] ?? true,
                onChanged: (v) => onToggleReminder(s.id, v),
              ),
            ),
            const Divider(height: 1),
          ],
          for (final r in reservations)
            ListTile(
              title: Row(
                children: [
                  Expanded(child: Text(r.title)),
                  if (r.sourceVersion == SourceVersion.aiDraft)
                    const TdayAiBadge(sourceVersion: SourceVersion.aiDraft),
                ],
              ),
              subtitle: Text(
                '예약 알림에서 추출 · ${r.placeName}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              trailing: r.sourceVersion == SourceVersion.aiDraft
                  ? FilledButton.tonal(
                      onPressed: () => onApproveReservation(r),
                      child: const Text('승인'),
                    )
                  : Switch(
                      value: reminderEnabled[r.id] ?? false,
                      onChanged: (v) => onToggleReminder(r.id, v),
                    ),
            ),
        ],
      ),
    );
  }

  Widget? _buildScheduleSubtitle(
    BuildContext context,
    TodoSchedule s,
    ColorScheme scheme,
  ) {
    final logs = store.changeLogs.where((l) => l.entityId == s.id).toList();
    final timeStr = s.dueAtUtc == null
        ? null
        : '${s.dueAtUtc!.toLocal().month}.${s.dueAtUtc!.toLocal().day} ${s.dueAtUtc!.toLocal().hour.toString().padLeft(2, '0')}:${s.dueAtUtc!.toLocal().minute.toString().padLeft(2, '0')}';
    if (logs.isEmpty) {
      return timeStr == null
          ? null
          : Text(
              timeStr,
              style: Theme.of(context).textTheme.bodySmall?.tabular,
            );
    }
    final latest = logs.last;
    return InkWell(
      onTap: () => store.revertChangeLog(latest.id),
      child: Text(
        '${timeStr != null ? '$timeStr · ' : ''}${latest.oldValue} → ${latest.newValue} (탭하여 되돌리기)',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: scheme.tertiary),
      ),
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

    return Card(
      child: Column(
        children: [
          for (var i = 0; i < habits.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _HabitTile(
              store: store,
              habit: habits[i],
              isDoneOnDate: store.isHabitCompletedOn(
                habits[i].id,
                selectedDate,
              ),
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
      ),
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
    final unit = habit.targetUnit ?? '30분';
    final pct = (monthlyRate * 100).round();
    return ListTile(
      onTap: onEdit,
      leading: Checkbox(value: isDoneOnDate, onChanged: (_) => onToggle()),
      title: Row(
        children: [
          _CategoryOrTypeAvatar(
            store: store,
            categoryId: habit.categoryId,
            fallbackIcon: Icons.loop_rounded,
          ),
          const SizedBox(width: TdaySpace.s8),
          Expanded(child: Text(habit.title)),
        ],
      ),
      subtitle: Text(
        '연속 $streakCount일 · 월 $pct% · $unit',
        style: Theme.of(context).textTheme.bodySmall?.tabular,
      ),
      trailing: isDoneOnDate
          ? FilledButton.tonal(onPressed: onConvert, child: const Text('일과 전환'))
          : null,
    );
  }
}

class _CategoryOrTypeAvatar extends StatelessWidget {
  const _CategoryOrTypeAvatar({
    required this.store,
    required this.categoryId,
    required this.fallbackIcon,
  });

  final TdayStore store;
  final String? categoryId;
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
        size: 28,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(TdayRadius.sm),
      ),
      child: Icon(fallbackIcon, size: 16, color: scheme.onSurfaceVariant),
    );
  }
}
