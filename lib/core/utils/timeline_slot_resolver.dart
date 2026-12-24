import '../domain/activity_models.dart';

/// Resolves the next default timeline block slot for [selectedDayStart].
///
/// If [dayBlocks] has existing non-deleted blocks, the new block starts at the
/// latest `endUtc.toLocal()` on that day and lasts 1 hour (clamped at next-day
/// `00:00`). When the day is empty, today floors [nowLocal] to 15 minutes and
/// other days default to `09:00 ~ 10:00`.
({DateTime startLocal, DateTime endLocal, bool crossesMidnight})
resolveNextTimelineSlot({
  required List<ActivityBlock> dayBlocks,
  required DateTime selectedDayStart,
  required DateTime nowLocal,
}) {
  final dayBase = DateTime(
    selectedDayStart.year,
    selectedDayStart.month,
    selectedDayStart.day,
  );
  final dayEnd = dayBase.add(const Duration(days: 1));
  final active = dayBlocks.where((b) => !b.isDeleted).toList();

  if (active.isNotEmpty) {
    final latestEnd = active
        .map((b) => b.endUtc.toLocal())
        .reduce((a, b) => a.isAfter(b) ? a : b);
    if (!latestEnd.isBefore(dayEnd)) {
      return (
        startLocal: DateTime(dayBase.year, dayBase.month, dayBase.day, 23, 0),
        endLocal: dayEnd,
        crossesMidnight: true,
      );
    }
    final startLocal = latestEnd.isBefore(dayBase) ? dayBase : latestEnd;
    var endLocal = startLocal.add(const Duration(hours: 1));
    if (endLocal.isAfter(dayEnd)) {
      endLocal = dayEnd;
    }
    return (
      startLocal: startLocal,
      endLocal: endLocal,
      crossesMidnight: !endLocal.isBefore(dayEnd),
    );
  }

  final isToday =
      dayBase.year == nowLocal.year &&
      dayBase.month == nowLocal.month &&
      dayBase.day == nowLocal.day;

  if (isToday) {
    final flooredMinute = (nowLocal.minute ~/ 15) * 15;
    final startLocal = DateTime(
      dayBase.year,
      dayBase.month,
      dayBase.day,
      nowLocal.hour,
      flooredMinute,
    );
    var endLocal = startLocal.add(const Duration(hours: 1));
    if (endLocal.isAfter(dayEnd)) {
      endLocal = dayEnd;
    }
    return (
      startLocal: startLocal,
      endLocal: endLocal,
      crossesMidnight: !endLocal.isBefore(dayEnd),
    );
  }

  return (
    startLocal: DateTime(dayBase.year, dayBase.month, dayBase.day, 9, 0),
    endLocal: DateTime(dayBase.year, dayBase.month, dayBase.day, 10, 0),
    crossesMidnight: false,
  );
}
