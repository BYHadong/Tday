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
    this.externalSource,
    this.externalId,
    this.externalEtag,
    this.externalCalendarId,
    this.externalRecurringId,
    this.endAtUtc,
    this.notes,
    this.location,
    this.updatedAtUtc,
    this.isAllDay = false,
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
  final String? externalSource;
  final String? externalId;
  final String? externalEtag;
  final String? externalCalendarId;
  final String? externalRecurringId;
  final DateTime? endAtUtc;
  final String? notes;
  final String? location;
  final DateTime? updatedAtUtc;
  final bool isAllDay;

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
    String? externalSource,
    String? externalId,
    String? externalEtag,
    String? externalCalendarId,
    bool clearExternalCalendarId = false,
    bool clearExternalSyncFields = false,
    String? externalRecurringId,
    DateTime? endAtUtc,
    String? notes,
    bool clearNotes = false,
    String? location,
    DateTime? updatedAtUtc,
    bool? isAllDay,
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
      externalSource: clearExternalSyncFields
          ? null
          : (externalSource ?? this.externalSource),
      externalId: clearExternalSyncFields
          ? null
          : (externalId ?? this.externalId),
      externalEtag: clearExternalSyncFields
          ? null
          : (externalEtag ?? this.externalEtag),
      externalCalendarId: clearExternalCalendarId
          ? null
          : (externalCalendarId ?? this.externalCalendarId),
      externalRecurringId: clearExternalSyncFields
          ? null
          : (externalRecurringId ?? this.externalRecurringId),
      endAtUtc: endAtUtc ?? this.endAtUtc,
      notes: clearNotes ? null : (notes ?? this.notes),
      location: location ?? this.location,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      isAllDay: isAllDay ?? this.isAllDay,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'type': type.name,
    'dueAtUtc': dueAtUtc?.toIso8601String(),
    'isCompleted': isCompleted,
    'categoryId': categoryId,
    'repeatRule': repeatRule,
    'targetUnit': targetUnit,
    'isDeleted': isDeleted,
    'externalSource': externalSource,
    'externalId': externalId,
    'externalEtag': externalEtag,
    'externalCalendarId': externalCalendarId,
    'externalRecurringId': externalRecurringId,
    'endAtUtc': endAtUtc?.toIso8601String(),
    'notes': notes,
    'location': location,
    'updatedAtUtc': updatedAtUtc?.toIso8601String(),
    'isAllDay': isAllDay,
  };

  factory TodoSchedule.fromJson(Map<String, Object?> json) => TodoSchedule(
    id: json['id'] as String,
    title: json['title'] as String,
    type: TodoType.values.byName(json['type'] as String),
    dueAtUtc: json['dueAtUtc'] == null
        ? null
        : DateTime.parse(json['dueAtUtc'] as String),
    isCompleted: json['isCompleted'] as bool? ?? false,
    categoryId: json['categoryId'] as String?,
    repeatRule: json['repeatRule'] as String? ?? '',
    targetUnit: json['targetUnit'] as String?,
    isDeleted: json['isDeleted'] as bool? ?? false,
    externalSource: json['externalSource'] as String?,
    externalId: json['externalId'] as String?,
    externalEtag: json['externalEtag'] as String?,
    externalCalendarId: json['externalCalendarId'] as String?,
    externalRecurringId: json['externalRecurringId'] as String?,
    endAtUtc: json['endAtUtc'] == null
        ? null
        : DateTime.parse(json['endAtUtc'] as String),
    notes: json['notes'] as String?,
    location: json['location'] as String?,
    updatedAtUtc: json['updatedAtUtc'] == null
        ? null
        : DateTime.parse(json['updatedAtUtc'] as String),
    isAllDay: json['isAllDay'] as bool? ?? false,
  );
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

  Map<String, Object?> toJson() => {
    'id': id,
    'todoScheduleId': todoScheduleId,
    'dateKey': dateKey,
    'completedAtUtc': completedAtUtc.toIso8601String(),
    'isCompleted': isCompleted,
  };

  factory HabitLog.fromJson(Map<String, Object?> json) => HabitLog(
    id: json['id'] as String,
    todoScheduleId: json['todoScheduleId'] as String,
    dateKey: json['dateKey'] as String,
    completedAtUtc: DateTime.parse(json['completedAtUtc'] as String),
    isCompleted: json['isCompleted'] as bool? ?? true,
  );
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

  Map<String, Object?> toJson() => {
    'id': id,
    'entityType': entityType,
    'entityId': entityId,
    'fieldName': fieldName,
    'oldValue': oldValue,
    'newValue': newValue,
    'changedBy': changedBy.name,
    'changedAtUtc': changedAtUtc.toIso8601String(),
  };

  factory ChangeLog.fromJson(Map<String, Object?> json) => ChangeLog(
    id: json['id'] as String,
    entityType: json['entityType'] as String,
    entityId: json['entityId'] as String,
    fieldName: json['fieldName'] as String,
    oldValue: json['oldValue'] as String,
    newValue: json['newValue'] as String,
    changedBy: SourceVersion.values.byName(
      json['changedBy'] as String? ?? 'manual',
    ),
    changedAtUtc: DateTime.parse(json['changedAtUtc'] as String),
  );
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

/// Metadata for a connected Google Calendar profile.
class GoogleCalendarInfo {
  const GoogleCalendarInfo({
    required this.id,
    required this.summary,
    this.primary = false,
    this.backgroundColor,
    this.accessRole,
  });

  final String id;
  final String summary;
  final bool primary;
  final String? backgroundColor;
  final String? accessRole;

  bool get isWritable =>
      accessRole == null || accessRole == 'owner' || accessRole == 'writer';

  Map<String, Object?> toJson() => {
    'id': id,
    'summary': summary,
    'primary': primary,
    'backgroundColor': backgroundColor,
    'accessRole': accessRole,
  };

  factory GoogleCalendarInfo.fromJson(Map<String, Object?> json) {
    final override = (json['summaryOverride'] as String?)?.trim();
    final summary = (json['summary'] as String?)?.trim();
    return GoogleCalendarInfo(
      id: json['id'] as String,
      summary: (override != null && override.isNotEmpty)
          ? override
          : ((summary != null && summary.isNotEmpty)
                ? summary
                : json['id'] as String),
      primary: json['primary'] as bool? ?? false,
      backgroundColor: json['backgroundColor'] as String?,
      accessRole: json['accessRole'] as String?,
    );
  }
}
