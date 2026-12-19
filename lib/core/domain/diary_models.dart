/// AI-generated or user-edited daily diary entry for a calendar date.
class DailyDiary {
  const DailyDiary({
    required this.dateKey,
    required this.text,
    required this.engine,
    required this.model,
    required this.createdAtUtc,
    this.isUserEdited = false,
  });

  /// Local calendar date key in `yyyy-MM-dd` format.
  final String dateKey;
  final String text;
  final String engine;
  final String model;
  final DateTime createdAtUtc;
  final bool isUserEdited;

  DailyDiary copyWith({
    String? dateKey,
    String? text,
    String? engine,
    String? model,
    DateTime? createdAtUtc,
    bool? isUserEdited,
  }) {
    return DailyDiary(
      dateKey: dateKey ?? this.dateKey,
      text: text ?? this.text,
      engine: engine ?? this.engine,
      model: model ?? this.model,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      isUserEdited: isUserEdited ?? this.isUserEdited,
    );
  }

  Map<String, Object?> toJson() => {
    'dateKey': dateKey,
    'text': text,
    'engine': engine,
    'model': model,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'isUserEdited': isUserEdited,
  };

  factory DailyDiary.fromJson(Map<String, Object?> json) => DailyDiary(
    dateKey: json['dateKey'] as String? ?? '',
    text: json['text'] as String? ?? '',
    engine: json['engine'] as String? ?? '휴리스틱',
    model: json['model'] as String? ?? 'heuristic',
    createdAtUtc:
        DateTime.tryParse(json['createdAtUtc'] as String? ?? '')?.toUtc() ??
        DateTime.now().toUtc(),
    isUserEdited: json['isUserEdited'] as bool? ?? false,
  );
}
