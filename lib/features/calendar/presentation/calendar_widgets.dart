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
                  _Dot(
                    color: isSelected
                        ? scheme.onPrimary
                        : (Theme.of(context).extension<TdayColors>()?.success ??
                              scheme.tertiary),
                  ),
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
    final successColor =
        Theme.of(context).extension<TdayColors>()?.success ?? scheme.tertiary;
    return Row(
      children: [
        _Dot(color: successColor),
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
                    label: Text('습관'),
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
    required this.todos,
    required this.onToggle,
    required this.onConvertToActivity,
    this.onEdit,
  });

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
                child: Text(todos[i].title),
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
    required this.habit,
    required this.isDoneOnDate,
    required this.streakCount,
    required this.monthlyRate,
    required this.onToggle,
    required this.onConvert,
    this.onEdit,
  });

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
      title: Text(habit.title),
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
