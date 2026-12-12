import 'enums.dart';

/// Task, scheduled event, or recurring habit.
class TodoSchedule {
  const TodoSchedule({
    required this.id,
    required this.title,
    required this.type,
    this.dueAtUtc,
    this.isCompleted = false,
    this.categoryId,
    this.repeatRule = '',
    this.targetUnit,
    this.isDeleted = false,
  });

  final String id;
  final String title;
  final TodoType type;
  final DateTime? dueAtUtc;
  final bool isCompleted;
  final String? categoryId;
  final String repeatRule;
  final String? targetUnit;
  final bool isDeleted;

  TodoSchedule copyWith({
    String? id,
    String? title,
    TodoType? type,
    DateTime? dueAtUtc,
    bool? isCompleted,
    String? categoryId,
    String? repeatRule,
    String? targetUnit,
    bool? isDeleted,
  }) {
    return TodoSchedule(
      id: id ?? this.id,
      title: title ?? this.title,
      type: type ?? this.type,
      dueAtUtc: dueAtUtc ?? this.dueAtUtc,
      isCompleted: isCompleted ?? this.isCompleted,
      categoryId: categoryId ?? this.categoryId,
      repeatRule: repeatRule ?? this.repeatRule,
      targetUnit: targetUnit ?? this.targetUnit,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

/// Daily completion record for a habit item.
class HabitLog {
  const HabitLog({
    required this.id,
    required this.todoScheduleId,
    required this.dateKey,
    required this.completedAtUtc,
    this.isCompleted = true,
  });

  final String id;
  final String todoScheduleId;
  final String dateKey;
  final DateTime completedAtUtc;
  final bool isCompleted;
}

/// Audit entry for reverting edits or tracking AI vs user changes.
class ChangeLog {
  const ChangeLog({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.fieldName,
    required this.oldValue,
    required this.newValue,
    required this.changedBy,
    required this.changedAtUtc,
  });

  final String id;
  final String entityType;
  final String entityId;
  final String fieldName;
  final String oldValue;
  final String newValue;
  final SourceVersion changedBy;
  final DateTime changedAtUtc;
}

/// Aggregated daily summary for statistics and 3-axis insights.
class SummaryStat {
  const SummaryStat({
    required this.dateKey,
    required this.totalMinutesByCategory,
    required this.totalExpenseByCategory,
    required this.totalExpense,
    required this.completedHabits,
  });

  final String dateKey;
  final Map<String, int> totalMinutesByCategory;
  final Map<String, int> totalExpenseByCategory;
  final int totalExpense;
  final int completedHabits;
}
