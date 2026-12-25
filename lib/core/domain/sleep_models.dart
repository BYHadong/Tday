/// Detection tier for a [SleepCandidate], ordered strictly by priority.
enum SleepSource {
  healthConnect,
  sleepApi,
  heuristic;

  /// Lower number = higher priority (`1` > `2` > `3`).
  int get tierPriority => switch (this) {
    SleepSource.healthConnect => 1,
    SleepSource.sleepApi => 2,
    SleepSource.heuristic => 3,
  };

  /// Korean UI chip label for this detection tier.
  String get label => switch (this) {
    SleepSource.healthConnect => 'Health Connect',
    SleepSource.sleepApi => 'Sleep API',
    SleepSource.heuristic => '자동 추정',
  };

  static SleepSource fromWire(String? raw) => switch (raw) {
    'healthConnect' => SleepSource.healthConnect,
    'sleepApi' => SleepSource.sleepApi,
    _ => SleepSource.heuristic,
  };
}

/// Availability and runtime permission state for 3-tier sleep detection.
class SleepPermissionStatus {
  const SleepPermissionStatus({
    this.healthConnectAvailable = false,
    this.healthConnectReadSleepGranted = false,
    this.activityRecognitionGranted = false,
    this.sleepApiRegistered = false,
  });

  final bool healthConnectAvailable;
  final bool healthConnectReadSleepGranted;
  final bool activityRecognitionGranted;
  final bool sleepApiRegistered;

  factory SleepPermissionStatus.fromMap(Map<String, Object?> map) =>
      SleepPermissionStatus(
        healthConnectAvailable: map['healthConnectAvailable'] as bool? ?? false,
        healthConnectReadSleepGranted:
            map['healthConnectReadSleepGranted'] as bool? ?? false,
        activityRecognitionGranted:
            map['activityRecognitionGranted'] as bool? ?? false,
        sleepApiRegistered: map['sleepApiRegistered'] as bool? ?? false,
      );

  Map<String, Object?> toMap() => {
    'healthConnectAvailable': healthConnectAvailable,
    'healthConnectReadSleepGranted': healthConnectReadSleepGranted,
    'activityRecognitionGranted': activityRecognitionGranted,
    'sleepApiRegistered': sleepApiRegistered,
  };
}

/// Unconfirmed sleep interval candidate produced by Tier 1/2/3 detection.
class SleepCandidate {
  const SleepCandidate({
    required this.id,
    required this.startUtc,
    required this.endUtc,
    required this.source,
    required this.confidence,
    this.stagesSummary,
  });

  final String id;
  final DateTime startUtc;
  final DateTime endUtc;
  final SleepSource source;
  final double confidence;
  final String? stagesSummary;

  int get durationMinutes {
    final mins = endUtc.difference(startUtc).inMinutes;
    return mins < 0 ? 0 : mins;
  }

  bool get crossesLocalMidnight {
    final s = startUtc.toLocal();
    final e = endUtc.toLocal();
    return s.year != e.year || s.month != e.month || s.day != e.day;
  }

  bool overlaps(DateTime otherStartUtc, DateTime otherEndUtc) =>
      endUtc.isAfter(otherStartUtc) && startUtc.isBefore(otherEndUtc);

  SleepCandidate copyWith({
    String? id,
    DateTime? startUtc,
    DateTime? endUtc,
    SleepSource? source,
    double? confidence,
    String? stagesSummary,
  }) => SleepCandidate(
    id: id ?? this.id,
    startUtc: startUtc ?? this.startUtc,
    endUtc: endUtc ?? this.endUtc,
    source: source ?? this.source,
    confidence: confidence ?? this.confidence,
    stagesSummary: stagesSummary ?? this.stagesSummary,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'startUtc': startUtc.toUtc().toIso8601String(),
    'endUtc': endUtc.toUtc().toIso8601String(),
    'source': source.name,
    'confidence': confidence,
    if (stagesSummary != null && stagesSummary!.isNotEmpty)
      'stagesSummary': stagesSummary,
  };

  factory SleepCandidate.fromJson(Map<String, Object?> json) => SleepCandidate(
    id: json['id'] as String? ?? '',
    startUtc: DateTime.parse(json['startUtc'] as String).toUtc(),
    endUtc: DateTime.parse(json['endUtc'] as String).toUtc(),
    source: SleepSource.fromWire(json['source'] as String?),
    confidence: (json['confidence'] as num?)?.toDouble() ?? 0.5,
    stagesSummary: json['stagesSummary'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SleepCandidate &&
          id == other.id &&
          startUtc == other.startUtc &&
          endUtc == other.endUtc &&
          source == other.source &&
          confidence == other.confidence &&
          stagesSummary == other.stagesSummary;

  @override
  int get hashCode =>
      Object.hash(id, startUtc, endUtc, source, confidence, stagesSummary);
}
