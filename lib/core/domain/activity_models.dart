import 'enums.dart';

/// Minute-granular UTC activity block; may cross midnight (`endUtc` on next day).
class ActivityBlock {
  const ActivityBlock({
    required this.id,
    required this.title,
    required this.startUtc,
    required this.endUtc,
    required this.categoryId,
    this.locationVisitId,
    this.note = '',
    this.sourceVersion = SourceVersion.manual,
    this.isDeleted = false,
    required this.updatedAtUtc,
  });

  final String id;
  final String title;
  final DateTime startUtc;
  final DateTime endUtc;
  final String categoryId;
  final String? locationVisitId;
  final String note;
  final SourceVersion sourceVersion;
  final bool isDeleted;
  final DateTime updatedAtUtc;

  /// Total duration in minutes (never negative).
  int get durationMinutes {
    final diff = endUtc.difference(startUtc).inMinutes;
    return diff < 0 ? 0 : diff;
  }

  /// Whether this block crosses local or UTC midnight.
  bool get crossesMidnight =>
      startUtc.year != endUtc.year ||
      startUtc.month != endUtc.month ||
      startUtc.day != endUtc.day;

  ActivityBlock copyWith({
    String? id,
    String? title,
    DateTime? startUtc,
    DateTime? endUtc,
    String? categoryId,
    String? locationVisitId,
    String? note,
    SourceVersion? sourceVersion,
    bool? isDeleted,
    DateTime? updatedAtUtc,
  }) {
    return ActivityBlock(
      id: id ?? this.id,
      title: title ?? this.title,
      startUtc: startUtc ?? this.startUtc,
      endUtc: endUtc ?? this.endUtc,
      categoryId: categoryId ?? this.categoryId,
      locationVisitId: locationVisitId ?? this.locationVisitId,
      note: note ?? this.note,
      sourceVersion: sourceVersion ?? this.sourceVersion,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActivityBlock &&
          id == other.id &&
          title == other.title &&
          startUtc == other.startUtc &&
          endUtc == other.endUtc &&
          categoryId == other.categoryId &&
          locationVisitId == other.locationVisitId &&
          note == other.note &&
          sourceVersion == other.sourceVersion &&
          isDeleted == other.isDeleted &&
          updatedAtUtc == other.updatedAtUtc;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    startUtc,
    endUtc,
    categoryId,
    locationVisitId,
    note,
    sourceVersion,
    isDeleted,
    updatedAtUtc,
  );
}

/// Geofence or place visit recorded on device.
class LocationVisit {
  const LocationVisit({
    required this.id,
    required this.placeName,
    required this.latitude,
    required this.longitude,
    required this.arrivedAtUtc,
    this.departedAtUtc,
    this.categoryId,
    this.sourceVersion = SourceVersion.aiDraft,
    this.isDeleted = false,
  });

  final String id;
  final String placeName;
  final double latitude;
  final double longitude;
  final DateTime arrivedAtUtc;
  final DateTime? departedAtUtc;
  final String? categoryId;
  final SourceVersion sourceVersion;
  final bool isDeleted;

  LocationVisit copyWith({
    String? id,
    String? placeName,
    double? latitude,
    double? longitude,
    DateTime? arrivedAtUtc,
    DateTime? departedAtUtc,
    String? categoryId,
    SourceVersion? sourceVersion,
    bool? isDeleted,
  }) {
    return LocationVisit(
      id: id ?? this.id,
      placeName: placeName ?? this.placeName,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      arrivedAtUtc: arrivedAtUtc ?? this.arrivedAtUtc,
      departedAtUtc: departedAtUtc ?? this.departedAtUtc,
      categoryId: categoryId ?? this.categoryId,
      sourceVersion: sourceVersion ?? this.sourceVersion,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

/// Single block inside a [RoutineTemplate].
class RoutineTemplateBlock {
  const RoutineTemplateBlock({
    required this.title,
    required this.categoryId,
    required this.startMinuteOfDay,
    required this.durationMinutes,
  });

  final String title;
  final String categoryId;
  final int startMinuteOfDay;
  final int durationMinutes;
}

/// Reusable routine template for quick activity creation.
class RoutineTemplate {
  const RoutineTemplate({
    required this.id,
    required this.title,
    required this.categoryId,
    required this.defaultDurationMinutes,
    this.preferredStartMinuteOfDay = 540,
    this.weekdays = const [1, 2, 3, 4, 5],
    this.blocks = const [],
    this.isActive = true,
  });

  final String id;
  final String title;
  final String categoryId;
  final int defaultDurationMinutes;
  final int preferredStartMinuteOfDay;
  final List<int> weekdays;
  final List<RoutineTemplateBlock> blocks;
  final bool isActive;
}

/// Short 3-second memo captured from the quick-capture sheet.
class QuickNote {
  const QuickNote({
    required this.id,
    required this.content,
    required this.createdAtUtc,
    this.activityBlockId,
    this.amount,
    this.mood,
    this.receiptPath,
    this.isProcessed = false,
    this.sourceVersion = SourceVersion.manual,
    this.isDeleted = false,
  });

  final String id;
  final String content;
  final DateTime createdAtUtc;
  final String? activityBlockId;
  final int? amount;
  final String? mood;
  final String? receiptPath;
  final bool isProcessed;
  final SourceVersion sourceVersion;
  final bool isDeleted;

  QuickNote copyWith({
    String? id,
    String? content,
    DateTime? createdAtUtc,
    String? activityBlockId,
    int? amount,
    String? mood,
    String? receiptPath,
    bool? isProcessed,
    SourceVersion? sourceVersion,
    bool? isDeleted,
  }) {
    return QuickNote(
      id: id ?? this.id,
      content: content ?? this.content,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      activityBlockId: activityBlockId ?? this.activityBlockId,
      amount: amount ?? this.amount,
      mood: mood ?? this.mood,
      receiptPath: receiptPath ?? this.receiptPath,
      isProcessed: isProcessed ?? this.isProcessed,
      sourceVersion: sourceVersion ?? this.sourceVersion,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}

/// Upcoming reservation extracted from notifications or entered manually.
class Reservation {
  const Reservation({
    required this.id,
    required this.title,
    required this.placeName,
    required this.scheduledAtUtc,
    this.confirmationCode = '',
    this.sourceVersion = SourceVersion.aiDraft,
    this.isDeleted = false,
  });

  final String id;
  final String title;
  final String placeName;
  final DateTime scheduledAtUtc;
  final String confirmationCode;
  final SourceVersion sourceVersion;
  final bool isDeleted;
}

/// Local file or receipt image attached to a record.
class Attachment {
  const Attachment({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.localPath,
    required this.byteSize,
    required this.createdAtUtc,
    required this.linkedEntityId,
  });

  final String id;
  final String fileName;
  final String mimeType;
  final String localPath;
  final int byteSize;
  final DateTime createdAtUtc;
  final String linkedEntityId;
}
