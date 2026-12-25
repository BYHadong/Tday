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
    this.photoPaths = const [],
    this.photoCloudIds = const {},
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
  final List<String> photoPaths;

  /// Maps local filename (or original path) to its Google Drive file ID in `Tday/media/`.
  final Map<String, String> photoCloudIds;
  final SourceVersion sourceVersion;
  final bool isDeleted;
  final DateTime updatedAtUtc;

  /// Total duration in minutes (never negative).
  int get durationMinutes {
    final diff = endUtc.difference(startUtc).inMinutes;
    return diff < 0 ? 0 : diff;
  }

  /// Whether this block crosses local midnight.
  bool get crossesLocalMidnight {
    final localStart = startUtc.toLocal();
    final localEnd = endUtc.toLocal();
    return localStart.year != localEnd.year ||
        localStart.month != localEnd.month ||
        localStart.day != localEnd.day;
  }

  /// Whether this block crosses local or UTC midnight.
  bool get crossesMidnight =>
      crossesLocalMidnight ||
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
    List<String>? photoPaths,
    Map<String, String>? photoCloudIds,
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
      photoPaths: photoPaths ?? this.photoPaths,
      photoCloudIds: photoCloudIds ?? this.photoCloudIds,
      sourceVersion: sourceVersion ?? this.sourceVersion,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'startUtc': startUtc.toIso8601String(),
    'endUtc': endUtc.toIso8601String(),
    'categoryId': categoryId,
    'locationVisitId': locationVisitId,
    'note': note,
    'photoPaths': photoPaths,
    if (photoCloudIds.isNotEmpty) 'photoCloudIds': photoCloudIds,
    'sourceVersion': sourceVersion.name,
    'isDeleted': isDeleted,
    'updatedAtUtc': updatedAtUtc.toIso8601String(),
  };

  factory ActivityBlock.fromJson(Map<String, Object?> json) => ActivityBlock(
    id: json['id'] as String,
    title: json['title'] as String,
    startUtc: DateTime.parse(json['startUtc'] as String),
    endUtc: DateTime.parse(json['endUtc'] as String),
    categoryId: json['categoryId'] as String,
    locationVisitId: json['locationVisitId'] as String?,
    note: json['note'] as String? ?? '',
    photoPaths: _parsePhotoPaths(json),
    photoCloudIds: _parsePhotoCloudIds(json),
    sourceVersion: SourceVersion.values.byName(
      json['sourceVersion'] as String? ?? 'manual',
    ),
    isDeleted: json['isDeleted'] as bool? ?? false,
    updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String),
  );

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
          _listEquals(photoPaths, other.photoPaths) &&
          _mapEquals(photoCloudIds, other.photoCloudIds) &&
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
    Object.hashAll(photoPaths),
    Object.hashAllUnordered(
      photoCloudIds.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    sourceVersion,
    isDeleted,
    updatedAtUtc,
  );

  static List<String> _parsePhotoPaths(Map<String, Object?> json) {
    final raw = json['photoPaths'];
    if (raw is List) {
      return raw.whereType<String>().where((e) => e.isNotEmpty).toList();
    }
    final single = json['photoPath'];
    if (single is String && single.isNotEmpty) {
      return [single];
    }
    return const [];
  }

  static Map<String, String> _parsePhotoCloudIds(Map<String, Object?> json) {
    final raw = json['photoCloudIds'];
    if (raw is! Map) return const {};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      if (entry.key is String && entry.value is String) {
        final v = (entry.value as String).trim();
        if (v.isNotEmpty) out[entry.key as String] = v;
      }
    }
    return out;
  }

  static bool _mapEquals(Map<String, String> a, Map<String, String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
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

  Map<String, Object?> toJson() => {
    'id': id,
    'placeName': placeName,
    'latitude': latitude,
    'longitude': longitude,
    'arrivedAtUtc': arrivedAtUtc.toIso8601String(),
    'departedAtUtc': departedAtUtc?.toIso8601String(),
    'categoryId': categoryId,
    'sourceVersion': sourceVersion.name,
    'isDeleted': isDeleted,
  };

  factory LocationVisit.fromJson(Map<String, Object?> json) => LocationVisit(
    id: json['id'] as String,
    placeName: json['placeName'] as String,
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    arrivedAtUtc: DateTime.parse(json['arrivedAtUtc'] as String),
    departedAtUtc: json['departedAtUtc'] == null
        ? null
        : DateTime.parse(json['departedAtUtc'] as String),
    categoryId: json['categoryId'] as String?,
    sourceVersion: SourceVersion.values.byName(
      json['sourceVersion'] as String? ?? 'aiDraft',
    ),
    isDeleted: json['isDeleted'] as bool? ?? false,
  );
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

  Map<String, Object?> toJson() => {
    'title': title,
    'categoryId': categoryId,
    'startMinuteOfDay': startMinuteOfDay,
    'durationMinutes': durationMinutes,
  };

  factory RoutineTemplateBlock.fromJson(Map<String, Object?> json) =>
      RoutineTemplateBlock(
        title: json['title'] as String,
        categoryId: json['categoryId'] as String,
        startMinuteOfDay: json['startMinuteOfDay'] as int,
        durationMinutes: json['durationMinutes'] as int,
      );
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
    this.startDateLocal,
    this.endDateLocal,
    this.note = '',
    this.isActive = true,
    this.updatedAtUtc,
  });

  final String id;
  final String title;
  final String categoryId;
  final int defaultDurationMinutes;
  final int preferredStartMinuteOfDay;
  final List<int> weekdays;
  final List<RoutineTemplateBlock> blocks;
  final DateTime? startDateLocal;
  final DateTime? endDateLocal;
  final String note;
  final bool isActive;
  final DateTime? updatedAtUtc;

  int get endMinuteOfDay =>
      (preferredStartMinuteOfDay + defaultDurationMinutes) % (24 * 60);

  RoutineTemplate copyWith({
    String? id,
    String? title,
    String? categoryId,
    int? defaultDurationMinutes,
    int? preferredStartMinuteOfDay,
    List<int>? weekdays,
    List<RoutineTemplateBlock>? blocks,
    DateTime? startDateLocal,
    DateTime? endDateLocal,
    bool clearStartDate = false,
    bool clearEndDate = false,
    String? note,
    bool? isActive,
    DateTime? updatedAtUtc,
  }) {
    return RoutineTemplate(
      id: id ?? this.id,
      title: title ?? this.title,
      categoryId: categoryId ?? this.categoryId,
      defaultDurationMinutes:
          defaultDurationMinutes ?? this.defaultDurationMinutes,
      preferredStartMinuteOfDay:
          preferredStartMinuteOfDay ?? this.preferredStartMinuteOfDay,
      weekdays: weekdays ?? this.weekdays,
      blocks: blocks ?? this.blocks,
      startDateLocal: clearStartDate
          ? null
          : (startDateLocal ?? this.startDateLocal),
      endDateLocal: clearEndDate ? null : (endDateLocal ?? this.endDateLocal),
      note: note ?? this.note,
      isActive: isActive ?? this.isActive,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  static String? _fmtDateOnly(DateTime? dt) {
    if (dt == null) return null;
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? _parseDateOnly(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'categoryId': categoryId,
    'defaultDurationMinutes': defaultDurationMinutes,
    'preferredStartMinuteOfDay': preferredStartMinuteOfDay,
    'weekdays': weekdays,
    'blocks': blocks.map((b) => b.toJson()).toList(),
    if (startDateLocal != null) 'startDateLocal': _fmtDateOnly(startDateLocal),
    if (endDateLocal != null) 'endDateLocal': _fmtDateOnly(endDateLocal),
    if (note.isNotEmpty) 'note': note,
    'isActive': isActive,
    if (updatedAtUtc != null)
      'updatedAtUtc': updatedAtUtc!.toUtc().toIso8601String(),
  };

  factory RoutineTemplate.fromJson(
    Map<String, Object?> json,
  ) => RoutineTemplate(
    id: json['id'] as String,
    title: json['title'] as String,
    categoryId: json['categoryId'] as String,
    defaultDurationMinutes: json['defaultDurationMinutes'] as int,
    preferredStartMinuteOfDay: json['preferredStartMinuteOfDay'] as int? ?? 540,
    weekdays:
        (json['weekdays'] as List<Object?>?)?.map((e) => e as int).toList() ??
        const [1, 2, 3, 4, 5],
    blocks:
        (json['blocks'] as List<Object?>?)
            ?.map(
              (e) => RoutineTemplateBlock.fromJson(e as Map<String, Object?>),
            )
            .toList() ??
        const [],
    startDateLocal: _parseDateOnly(json['startDateLocal']),
    endDateLocal: _parseDateOnly(json['endDateLocal']),
    note: json['note'] as String? ?? '',
    isActive: json['isActive'] as bool? ?? true,
    updatedAtUtc: json['updatedAtUtc'] is String
        ? DateTime.tryParse(json['updatedAtUtc'] as String)?.toUtc()
        : null,
  );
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
    this.updatedAtUtc,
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
  final DateTime? updatedAtUtc;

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
    DateTime? updatedAtUtc,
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
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'content': content,
    'createdAtUtc': createdAtUtc.toIso8601String(),
    'activityBlockId': activityBlockId,
    'amount': amount,
    'mood': mood,
    'receiptPath': receiptPath,
    'isProcessed': isProcessed,
    'sourceVersion': sourceVersion.name,
    'isDeleted': isDeleted,
    if (updatedAtUtc != null)
      'updatedAtUtc': updatedAtUtc!.toUtc().toIso8601String(),
  };

  factory QuickNote.fromJson(Map<String, Object?> json) => QuickNote(
    id: json['id'] as String,
    content: json['content'] as String,
    createdAtUtc: DateTime.parse(json['createdAtUtc'] as String),
    activityBlockId: json['activityBlockId'] as String?,
    amount: json['amount'] as int?,
    mood: json['mood'] as String?,
    receiptPath: json['receiptPath'] as String?,
    isProcessed: json['isProcessed'] as bool? ?? false,
    sourceVersion: SourceVersion.values.byName(
      json['sourceVersion'] as String? ?? 'manual',
    ),
    isDeleted: json['isDeleted'] as bool? ?? false,
    updatedAtUtc: json['updatedAtUtc'] is String
        ? DateTime.tryParse(json['updatedAtUtc'] as String)?.toUtc()
        : null,
  );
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
    this.updatedAtUtc,
  });

  final String id;
  final String title;
  final String placeName;
  final DateTime scheduledAtUtc;
  final String confirmationCode;
  final SourceVersion sourceVersion;
  final bool isDeleted;
  final DateTime? updatedAtUtc;

  Reservation copyWith({
    String? title,
    String? placeName,
    DateTime? scheduledAtUtc,
    String? confirmationCode,
    SourceVersion? sourceVersion,
    bool? isDeleted,
    DateTime? updatedAtUtc,
  }) => Reservation(
    id: id,
    title: title ?? this.title,
    placeName: placeName ?? this.placeName,
    scheduledAtUtc: scheduledAtUtc ?? this.scheduledAtUtc,
    confirmationCode: confirmationCode ?? this.confirmationCode,
    sourceVersion: sourceVersion ?? this.sourceVersion,
    isDeleted: isDeleted ?? this.isDeleted,
    updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'placeName': placeName,
    'scheduledAtUtc': scheduledAtUtc.toIso8601String(),
    'confirmationCode': confirmationCode,
    'sourceVersion': sourceVersion.name,
    'isDeleted': isDeleted,
    if (updatedAtUtc != null)
      'updatedAtUtc': updatedAtUtc!.toUtc().toIso8601String(),
  };

  factory Reservation.fromJson(Map<String, Object?> json) => Reservation(
    id: json['id'] as String,
    title: json['title'] as String,
    placeName: json['placeName'] as String,
    scheduledAtUtc: DateTime.parse(json['scheduledAtUtc'] as String),
    confirmationCode: json['confirmationCode'] as String? ?? '',
    sourceVersion: SourceVersion.values.byName(
      json['sourceVersion'] as String? ?? 'aiDraft',
    ),
    isDeleted: json['isDeleted'] as bool? ?? false,
    updatedAtUtc: json['updatedAtUtc'] is String
        ? DateTime.tryParse(json['updatedAtUtc'] as String)?.toUtc()
        : null,
  );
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

  Map<String, Object?> toJson() => {
    'id': id,
    'fileName': fileName,
    'mimeType': mimeType,
    'localPath': localPath,
    'byteSize': byteSize,
    'createdAtUtc': createdAtUtc.toIso8601String(),
    'linkedEntityId': linkedEntityId,
  };

  factory Attachment.fromJson(Map<String, Object?> json) => Attachment(
    id: json['id'] as String,
    fileName: json['fileName'] as String,
    mimeType: json['mimeType'] as String,
    localPath: json['localPath'] as String,
    byteSize: json['byteSize'] as int,
    createdAtUtc: DateTime.parse(json['createdAtUtc'] as String),
    linkedEntityId: json['linkedEntityId'] as String,
  );
}
