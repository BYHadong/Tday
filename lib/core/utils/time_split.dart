import '../domain/activity_models.dart';

/// Returns `YYYY-MM-DD` key for [dt].
String formatDateKey(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Formats minutes into Korean duration text (e.g. `1시간 30분`).
String formatDurationMinutes(int minutes) {
  if (minutes <= 0) return '0분';
  final hours = minutes ~/ 60;
  final mins = minutes % 60;
  if (hours == 0) return '$mins분';
  if (mins == 0) return '$hours시간';
  return '$hours시간 $mins분';
}

/// Splits [block] across `00:00` midnight boundaries so no day exceeds 1440m.
///
/// Keys are midnight [DateTime] values in UTC (or local when [useLocal] is true).
Map<DateTime, int> splitActivityByDay(
  ActivityBlock block, {
  bool useLocal = false,
}) {
  final start = useLocal ? block.startUtc.toLocal() : block.startUtc.toUtc();
  final end = useLocal ? block.endUtc.toLocal() : block.endUtc.toUtc();
  if (!end.isAfter(start)) return const {};

  final result = <DateTime, int>{};
  var cursor = start;
  while (cursor.isBefore(end)) {
    final dayStart = useLocal
        ? DateTime(cursor.year, cursor.month, cursor.day)
        : DateTime.utc(cursor.year, cursor.month, cursor.day);
    final nextMidnight = useLocal
        ? DateTime(cursor.year, cursor.month, cursor.day + 1)
        : DateTime.utc(cursor.year, cursor.month, cursor.day + 1);
    final segmentEnd = end.isBefore(nextMidnight) ? end : nextMidnight;
    final minutes = segmentEnd.difference(cursor).inMinutes;
    if (minutes > 0) {
      result[dayStart] = (result[dayStart] ?? 0) + minutes;
    }
    cursor = segmentEnd;
  }
  return result;
}
