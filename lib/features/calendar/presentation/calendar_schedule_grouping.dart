import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';

/// Grouping category for upcoming schedules in the Calendar `예정` panel.
enum ScheduleGroupCategory {
  general('일반 예정', Icons.event_available_rounded),
  dailyRepeat('매일 반복', Icons.repeat_rounded),
  weeklyRepeat('매주 반복', Icons.view_week_rounded),
  biweeklyRepeat('격주 반복', Icons.date_range_rounded),
  monthlyRepeat('매월 · 정기 반복', Icons.calendar_month_rounded),
  yearlyRepeat('매년 · 주기 반복', Icons.event_repeat_rounded),
  birthday('생일', Icons.cake_outlined);

  const ScheduleGroupCategory(this.label, this.icon);

  final String label;
  final IconData icon;

  bool get isRecurring =>
      this == dailyRepeat ||
      this == weeklyRepeat ||
      this == biweeklyRepeat ||
      this == monthlyRepeat ||
      this == yearlyRepeat;
}

/// Filter chip options for the `예정` tab.
enum ScheduleFilterKind {
  all('전체'),
  general('일반'),
  recurring('반복'),
  birthday('생일');

  const ScheduleFilterKind(this.label);

  final String label;
}

/// Sort options for the `예정` tab.
enum ScheduleSortOrder {
  nearestDate('가까운순'),
  furthestDate('늦은순'),
  titleAsc('이름순'),
  profile('프로필순');

  const ScheduleSortOrder(this.label);

  final String label;
}

/// A bundled schedule series (1 or more upcoming occurrences of the same task).
class ScheduleSeriesGroup {
  const ScheduleSeriesGroup({
    required this.seriesKey,
    required this.title,
    required this.category,
    required this.occurrences,
    this.calendarId,
    this.calendarSummary,
  });

  final String seriesKey;
  final String title;
  final ScheduleGroupCategory category;
  final List<TodoSchedule> occurrences;
  final String? calendarId;
  final String? calendarSummary;

  TodoSchedule get nextOccurrence => occurrences.first;
}

final RegExp _birthdayTitlePattern = RegExp(
  r'(생일|생신|birthday|\bb-?day\b)',
  caseSensitive: false,
);
final RegExp _birthdayCalendarPattern = RegExp(
  r'(생일|생신|birthday)',
  caseSensitive: false,
);
final RegExp _googleInstancePattern = RegExp(r'^(.+)_(\d{8}(?:T\d{6}Z)?)$');

/// Returns the local calendar date on which [s] should be displayed.
///
/// Google Calendar all-day events are stored as `YYYY-MM-DDT00:00:00Z`, so we
/// read their UTC year/month/day directly rather than shifting by local offset.
DateTime? scheduleDisplayDate(TodoSchedule s) {
  final due = s.dueAtUtc;
  if (due == null) return null;
  if (s.isAllDay && s.externalSource == 'googleCalendar') {
    return DateTime(due.year, due.month, due.day);
  }
  final local = due.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// Returns `true` if [s] has not yet ended relative to [nowLocal].
bool isUpcomingSchedule(TodoSchedule s, DateTime nowLocal) {
  if (s.isDeleted) return false;
  final due = s.dueAtUtc;
  if (due == null) return true;

  final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
  if (s.isAllDay) {
    final startDay = scheduleDisplayDate(s)!;
    DateTime lastDay = startDay;
    final end = s.endAtUtc;
    if (end != null) {
      // Google Calendar all-day end.date is exclusive (midnight of the next day).
      final inclusiveEnd = end.subtract(const Duration(days: 1));
      final candidate = s.externalSource == 'googleCalendar'
          ? DateTime(inclusiveEnd.year, inclusiveEnd.month, inclusiveEnd.day)
          : DateTime(
              inclusiveEnd.toLocal().year,
              inclusiveEnd.toLocal().month,
              inclusiveEnd.toLocal().day,
            );
      if (candidate.isAfter(startDay)) {
        lastDay = candidate;
      }
    }
    return !lastDay.isBefore(todayStart);
  }

  final dueLocal = due.toLocal();
  final effectiveEnd =
      s.endAtUtc?.toLocal() ??
      DateTime(dueLocal.year, dueLocal.month, dueLocal.day, 23, 59, 59);
  return !effectiveEnd.isBefore(nowLocal);
}

/// Returns `true` if [r] is an unapproved AI draft or is scheduled today/later.
bool isUpcomingReservation(Reservation r, DateTime nowLocal) {
  if (r.sourceVersion == SourceVersion.aiDraft) return true;
  final local = r.scheduledAtUtc.toLocal();
  final resDay = DateTime(local.year, local.month, local.day);
  final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
  return !resDay.isBefore(todayStart);
}

/// Formats a schedule's date/time for list subtitles (`M.D · 종일` or `M.D HH:mm`).
String? formatScheduleDateTime(TodoSchedule s) {
  final due = s.dueAtUtc;
  if (due == null) return null;
  if (s.isAllDay) {
    final d = scheduleDisplayDate(s)!;
    return '${d.month}.${d.day} · 종일';
  }
  final l = due.toLocal();
  final hh = l.hour.toString().padLeft(2, '0');
  final mm = l.minute.toString().padLeft(2, '0');
  return '${l.month}.${l.day} $hh:$mm';
}

/// Returns `true` if [s] represents a birthday/anniversary-of-birth event.
bool isBirthdaySchedule(TodoSchedule s, {String? calendarSummary}) {
  if (_birthdayTitlePattern.hasMatch(s.title)) return true;
  if (calendarSummary != null &&
      _birthdayCalendarPattern.hasMatch(calendarSummary)) {
    return true;
  }
  return false;
}

/// Bundles upcoming schedules into series groups, classifies them into
/// birthday / recurrence-cycle / general categories, filters, and sorts them.
List<ScheduleSeriesGroup> buildScheduleSeriesGroups({
  required List<TodoSchedule> allSchedules,
  required DateTime nowLocal,
  required Map<String, String> calendarSummariesById,
  ScheduleFilterKind filter = ScheduleFilterKind.all,
  ScheduleSortOrder sortOrder = ScheduleSortOrder.nearestDate,
}) {
  final activeAll = allSchedules.where((s) => !s.isDeleted).toList();
  final titleCounts = <String, int>{};
  for (final s in activeAll) {
    final key = '${s.externalCalendarId ?? 'local'}|${_normTitle(s.title)}';
    titleCounts[key] = (titleCounts[key] ?? 0) + 1;
  }

  final allBySeries = <String, List<TodoSchedule>>{};
  for (final s in activeAll) {
    final calSummary = s.externalCalendarId == null
        ? null
        : calendarSummariesById[s.externalCalendarId!];
    final key = _resolveSeriesKey(
      s,
      titleCounts: titleCounts,
      calendarSummary: calSummary,
    );
    allBySeries.putIfAbsent(key, () => []).add(s);
  }

  final upcomingBySeries = <String, List<TodoSchedule>>{};
  for (final s in activeAll) {
    if (!isUpcomingSchedule(s, nowLocal)) continue;
    final calSummary = s.externalCalendarId == null
        ? null
        : calendarSummariesById[s.externalCalendarId!];
    final key = _resolveSeriesKey(
      s,
      titleCounts: titleCounts,
      calendarSummary: calSummary,
    );
    upcomingBySeries.putIfAbsent(key, () => []).add(s);
  }

  final groups = <ScheduleSeriesGroup>[];
  for (final entry in upcomingBySeries.entries) {
    final occs = List<TodoSchedule>.from(entry.value)
      ..sort(_compareScheduleAscending);
    final first = occs.first;
    final calId = first.externalCalendarId;
    final calSummary = calId == null ? null : calendarSummariesById[calId];
    final fullSeries = allBySeries[entry.key] ?? occs;
    final category = _inferCategory(
      fullSeries: fullSeries,
      calendarSummary: calSummary,
    );

    final matchesFilter = switch (filter) {
      ScheduleFilterKind.all => true,
      ScheduleFilterKind.general => category == ScheduleGroupCategory.general,
      ScheduleFilterKind.recurring => category.isRecurring,
      ScheduleFilterKind.birthday => category == ScheduleGroupCategory.birthday,
    };
    if (!matchesFilter) continue;

    groups.add(
      ScheduleSeriesGroup(
        seriesKey: entry.key,
        title: first.title,
        category: category,
        occurrences: occs,
        calendarId: calId,
        calendarSummary: calSummary,
      ),
    );
  }

  groups.sort((a, b) => _compareGroups(a, b, sortOrder));
  return groups;
}

String _normTitle(String title) =>
    title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String _resolveSeriesKey(
  TodoSchedule s, {
  required Map<String, int> titleCounts,
  String? calendarSummary,
}) {
  final calKey = s.externalCalendarId ?? 'local';
  final norm = _normTitle(s.title);
  if (isBirthdaySchedule(s, calendarSummary: calendarSummary)) {
    return 'bday:$calKey:$norm';
  }
  final recId = s.externalRecurringId;
  if (recId != null && recId.isNotEmpty) {
    return 'rec:$calKey:$recId';
  }
  final extId = s.externalId;
  if (extId != null) {
    final match = _googleInstancePattern.firstMatch(extId);
    if (match != null) {
      return 'ginst:$calKey:${match.group(1)}';
    }
  }
  if (s.repeatRule.trim().isNotEmpty ||
      (titleCounts['$calKey|$norm'] ?? 0) >= 2) {
    return 'title:$calKey:$norm';
  }
  return 'single:${s.id}';
}

ScheduleGroupCategory _inferCategory({
  required List<TodoSchedule> fullSeries,
  String? calendarSummary,
}) {
  final sample = fullSeries.first;
  if (isBirthdaySchedule(sample, calendarSummary: calendarSummary)) {
    return ScheduleGroupCategory.birthday;
  }

  final rule = sample.repeatRule.trim().toLowerCase();
  if (rule.contains('daily') || rule.contains('매일')) {
    return ScheduleGroupCategory.dailyRepeat;
  }
  if (rule.contains('biweekly') || rule.contains('격주')) {
    return ScheduleGroupCategory.biweeklyRepeat;
  }
  if (rule.contains('weekly') || rule.contains('매주')) {
    return ScheduleGroupCategory.weeklyRepeat;
  }
  if (rule.contains('monthly') || rule.contains('매월')) {
    return ScheduleGroupCategory.monthlyRepeat;
  }
  if (rule.contains('yearly') ||
      rule.contains('annually') ||
      rule.contains('매년')) {
    return ScheduleGroupCategory.yearlyRepeat;
  }

  final dated = fullSeries.where((s) => s.dueAtUtc != null).toList()
    ..sort(_compareScheduleAscending);
  if (dated.length >= 2) {
    final gaps = <int>[];
    for (var i = 1; i < dated.length; i++) {
      final prev = scheduleDisplayDate(dated[i - 1])!;
      final curr = scheduleDisplayDate(dated[i])!;
      final diff = curr.difference(prev).inDays;
      if (diff > 0) gaps.add(diff);
    }
    if (gaps.isNotEmpty) {
      gaps.sort();
      final median = gaps[gaps.length ~/ 2];
      if (median <= 2) return ScheduleGroupCategory.dailyRepeat;
      if (median <= 10) return ScheduleGroupCategory.weeklyRepeat;
      if (median <= 20) return ScheduleGroupCategory.biweeklyRepeat;
      if (median <= 70) return ScheduleGroupCategory.monthlyRepeat;
      return ScheduleGroupCategory.yearlyRepeat;
    }
    return ScheduleGroupCategory.monthlyRepeat;
  }

  final hasRecurringMarker =
      (sample.externalRecurringId?.isNotEmpty ?? false) ||
      (sample.externalId != null &&
          _googleInstancePattern.hasMatch(sample.externalId!)) ||
      sample.repeatRule.trim().isNotEmpty;
  if (hasRecurringMarker) {
    return ScheduleGroupCategory.yearlyRepeat;
  }
  return ScheduleGroupCategory.general;
}

int _compareScheduleAscending(TodoSchedule a, TodoSchedule b) {
  final da = a.dueAtUtc;
  final db = b.dueAtUtc;
  if (da == null && db == null) return a.title.compareTo(b.title);
  if (da == null) return 1;
  if (db == null) return -1;
  final cmp = da.compareTo(db);
  return cmp != 0 ? cmp : a.title.compareTo(b.title);
}

int _compareGroups(
  ScheduleSeriesGroup a,
  ScheduleSeriesGroup b,
  ScheduleSortOrder sortOrder,
) {
  switch (sortOrder) {
    case ScheduleSortOrder.nearestDate:
      return _compareScheduleAscending(a.nextOccurrence, b.nextOccurrence);
    case ScheduleSortOrder.furthestDate:
      final da = a.nextOccurrence.dueAtUtc;
      final db = b.nextOccurrence.dueAtUtc;
      if (da == null && db == null) return a.title.compareTo(b.title);
      if (da == null) return 1;
      if (db == null) return -1;
      final cmp = db.compareTo(da);
      return cmp != 0 ? cmp : a.title.compareTo(b.title);
    case ScheduleSortOrder.titleAsc:
      final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      return cmp != 0
          ? cmp
          : _compareScheduleAscending(a.nextOccurrence, b.nextOccurrence);
    case ScheduleSortOrder.profile:
      final pa = (a.calendarSummary ?? '').toLowerCase();
      final pb = (b.calendarSummary ?? '').toLowerCase();
      final cmp = pa.compareTo(pb);
      return cmp != 0
          ? cmp
          : _compareScheduleAscending(a.nextOccurrence, b.nextOccurrence);
  }
}
