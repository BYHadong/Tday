/// Formats [local] as `'YY-MM-dd HH:mm'` (e.g. `26-12-24 14:30`).
String formatYyMmDdHm(DateTime local) {
  final yy = (local.year % 100).toString().padLeft(2, '0');
  final mm = local.month.toString().padLeft(2, '0');
  final dd = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final min = local.minute.toString().padLeft(2, '0');
  return '$yy-$mm-$dd $hh:$min';
}

/// Formats an all-day [localDate] as `'YY-MM-dd · 종일'`.
String formatYyMmDdAllDay(DateTime localDate) {
  final yy = (localDate.year % 100).toString().padLeft(2, '0');
  final mm = localDate.month.toString().padLeft(2, '0');
  final dd = localDate.day.toString().padLeft(2, '0');
  return '$yy-$mm-$dd · 종일';
}
