import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

enum CalendarDetailTab { todo, schedule, habit }

/// Monthly/weekly calendar header and day grid with routine/expense dot indicators.
class CalendarMonthGrid extends StatelessWidget {
  const CalendarMonthGrid({
    super.key,
    required this.focusedMonth,
    required this.selectedDate,
    required this.isWeekly,
    required this.routineDateKeys,
    required this.expenseDateKeys,
    required this.onToggleWeekly,
    required this.onChangeMonth,
    required this.onSelectDate,
  });

  final DateTime focusedMonth;
  final DateTime selectedDate;
  final bool isWeekly;
  final Set<String> routineDateKeys;
  final Set<String> expenseDateKeys;
  final ValueChanged<bool> onToggleWeekly;
  final ValueChanged<int> onChangeMonth;
  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final days = _buildVisibleDays();
    final weekdays = const ['일', '월', '화', '수', '목', '금', '토'];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${focusedMonth.year}년 ${focusedMonth.month}월',
                    style: Theme.of(context).textTheme.titleMedium?.tabular,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: '이전',
                  onPressed: () => onChangeMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: '다음',
                  onPressed: () => onChangeMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('월')),
                    ButtonSegment(value: true, label: Text('주')),
                  ],
                  selected: {isWeekly},
                  onSelectionChanged: (v) => onToggleWeekly(v.first),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            Row(
              children: weekdays
                  .map(
                    (w) => Expanded(
                      child: Center(
                        child: Text(
                          w,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: TdaySpace.s8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                childAspectRatio: 1.0,
              ),
              itemCount: days.length,
              itemBuilder: (context, index) {
                final day = days[index];
                final key = formatDateKey(day);
                final isSelected = formatDateKey(selectedDate) == key;
                final isCurrentMonth = day.month == focusedMonth.month;
                return _CalendarDayCell(
                  day: day,
                  isSelected: isSelected,
                  isCurrentMonth: isCurrentMonth,
                  hasRoutine: routineDateKeys.contains(key),
                  hasExpense: expenseDateKeys.contains(key),
                  onTap: () => onSelectDate(day),
                );
              },
            ),
          ],
        ),
      ),
    );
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
    final start = first.subtract(Duration(days: leading));
    return List.generate(35, (i) => start.add(Duration(days: i)));
  }
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    required this.day,
    required this.isSelected,
    required this.isCurrentMonth,
    required this.hasRoutine,
    required this.hasExpense,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool isCurrentMonth;
  final bool hasRoutine;
  final bool hasExpense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.sm),
      child: Container(
        decoration: isSelected
            ? BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(TdayRadius.full),
              )
            : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${day.day}',
              style: Theme.of(context).textTheme.bodyMedium?.tabular.copyWith(
                color: isSelected
                    ? scheme.onPrimary
                    : isCurrentMonth
                    ? scheme.onSurface
                    : scheme.outline,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (hasRoutine)
                  _Dot(color: isSelected ? scheme.onPrimary : scheme.tertiary),
                if (hasRoutine && hasExpense) const SizedBox(width: 3),
                if (hasExpense)
                  _Dot(color: isSelected ? scheme.onPrimary : scheme.primary),
              ],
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

/// Legend for calendar dot indicators.
class CalendarLegendRow extends StatelessWidget {
  const CalendarLegendRow({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        _Dot(color: scheme.tertiary),
        const SizedBox(width: TdaySpace.s4),
        Text('루틴 달성', style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(width: TdaySpace.s16),
        _Dot(color: scheme.primary),
        const SizedBox(width: TdaySpace.s4),
        Text('지출', style: Theme.of(context).textTheme.labelSmall),
      ],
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

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<CalendarDetailTab>(
          segments: const [
            ButtonSegment(value: CalendarDetailTab.todo, label: Text('할일')),
            ButtonSegment(value: CalendarDetailTab.schedule, label: Text('예정')),
            ButtonSegment(value: CalendarDetailTab.habit, label: Text('습관')),
          ],
          selected: {selectedTab},
          onSelectionChanged: (v) => onTabChanged(v.first),
        ),
        const SizedBox(height: TdaySpace.s12),
        if (selectedTab == CalendarDetailTab.todo)
          _TodoTabList(
            todos: store.todos.where((t) => t.type == TodoType.todo).toList(),
            onToggle: store.toggleTodo,
            onConvertToActivity: onConvertToActivity,
          )
        else if (selectedTab == CalendarDetailTab.schedule)
          _ScheduleTabList(
            store: store,
            schedules:
                store.todos.where((t) => t.type == TodoType.schedule).toList(),
            reservations: reservations,
            reminderEnabled: reminderEnabled,
            onToggleReminder: onToggleReminder,
            onApproveReservation: onApproveReservation,
          )
        else
          _HabitTabList(
            habits: store.todos.where((t) => t.type == TodoType.habit).toList(),
            habitLogs: store.habitLogs,
            onToggle: store.toggleTodo,
            onConvertToActivity: onConvertToActivity,
          ),
      ],
    );
  }
}

class _TodoTabList extends StatelessWidget {
  const _TodoTabList({
    required this.todos,
    required this.onToggle,
    required this.onConvertToActivity,
  });

  final List<TodoSchedule> todos;
  final ValueChanged<String> onToggle;
  final ValueChanged<TodoSchedule> onConvertToActivity;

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
              title: Text(todos[i].title),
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
}

class _ScheduleTabList extends StatelessWidget {
  const _ScheduleTabList({
    required this.store,
    required this.schedules,
    required this.reservations,
    required this.reminderEnabled,
    required this.onToggleReminder,
    required this.onApproveReservation,
  });

  final TdayStore store;
  final List<TodoSchedule> schedules;
  final List<Reservation> reservations;
  final Map<String, bool> reminderEnabled;
  final void Function(String id, bool enabled) onToggleReminder;
  final ValueChanged<Reservation> onApproveReservation;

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
              title: Text(s.title),
              subtitle: _buildChangeLogNote(context, s.id, scheme),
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

  Widget? _buildChangeLogNote(
    BuildContext context,
    String entityId,
    ColorScheme scheme,
  ) {
    final logs = store.changeLogs.where((l) => l.entityId == entityId).toList();
    if (logs.isEmpty) return null;
    final latest = logs.last;
    return InkWell(
      onTap: () => store.revertChangeLog(latest.id),
      child: Text(
        '${latest.oldValue} → ${latest.newValue} (탭하여 되돌리기)',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: scheme.tertiary,
        ),
      ),
    );
  }
}

class _HabitTabList extends StatelessWidget {
  const _HabitTabList({
    required this.habits,
    required this.habitLogs,
    required this.onToggle,
    required this.onConvertToActivity,
  });

  final List<TodoSchedule> habits;
  final List<HabitLog> habitLogs;
  final ValueChanged<String> onToggle;
  final ValueChanged<TodoSchedule> onConvertToActivity;

  @override
  Widget build(BuildContext context) {
    if (habits.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: Center(child: Text('등록된 습관이 없습니다.')),
        ),
      );
    }

    return Card(
      child: Column(
        children: [
          for (var i = 0; i < habits.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _HabitTile(
              habit: habits[i],
              streakCount: habitLogs
                  .where((l) => l.todoScheduleId == habits[i].id && l.isCompleted)
                  .length,
              onToggle: () => onToggle(habits[i].id),
              onConvert: () => onConvertToActivity(habits[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _HabitTile extends StatelessWidget {
  const _HabitTile({
    required this.habit,
    required this.streakCount,
    required this.onToggle,
    required this.onConvert,
  });

  final TodoSchedule habit;
  final int streakCount;
  final VoidCallback onToggle;
  final VoidCallback onConvert;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Checkbox(value: habit.isCompleted, onChanged: (_) => onToggle()),
      title: Text(habit.title),
      subtitle: Text(
        '연속 $streakCount일 달성 · 30분',
        style: Theme.of(context).textTheme.bodySmall?.tabular,
      ),
      trailing: habit.isCompleted
          ? FilledButton.tonal(
              onPressed: onConvert,
              child: const Text('일과 전환'),
            )
          : null,
    );
  }
}
