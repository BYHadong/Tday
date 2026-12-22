import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import 'calendar_schedule_grouping.dart';

/// Semantic keyword classification for upcoming todos & schedules.
enum UpcomingKeywordCategory {
  birthday('생일', Icons.cake_outlined, TdayTone.pink),
  finance('금융·결제', Icons.account_balance_wallet_outlined, TdayTone.peach),
  academic('학사·발표', Icons.school_outlined, TdayTone.sky),
  medical('예약·방문', Icons.medical_services_outlined, TdayTone.mint),
  work('업무·미팅', Icons.work_outline_rounded, TdayTone.lavender),
  recurring('반복 일정', Icons.repeat_rounded, TdayTone.sky),
  todoGeneral('할 일', Icons.task_alt_rounded, TdayTone.sky),
  scheduleGeneral('예정', Icons.event_available_rounded, TdayTone.lavender);

  const UpcomingKeywordCategory(this.label, this.icon, this.tone);

  final String label;
  final IconData icon;
  final TdayTone tone;
}

/// A deduplicated/bundled upcoming item for Home and Calendar summaries.
class UpcomingBundledItem {
  const UpcomingBundledItem({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.keyword,
    required this.primaryItem,
    required this.bundledItems,
    required this.showCheckbox,
    this.badgeText,
  });

  final String key;
  final String title;
  final String subtitle;
  final String? badgeText;
  final UpcomingKeywordCategory keyword;
  final TodoSchedule primaryItem;
  final List<TodoSchedule> bundledItems;

  /// Only true for actionable `TodoType.todo` items; never for `TodoType.schedule`.
  final bool showCheckbox;
}

/// Summary result of [buildUpcomingHomeBundles].
class UpcomingBundleSummary {
  const UpcomingBundleSummary({
    required this.entries,
    required this.activeTodoCount,
    required this.upcomingScheduleSeriesCount,
  });

  final List<UpcomingBundledItem> entries;
  final int activeTodoCount;
  final int upcomingScheduleSeriesCount;

  int get totalCount => entries.length;
}

final RegExp _financePattern = RegExp(
  r'(결제|납부|구독|정산|등록금|세금|보험|통신비|카드값|월세|관리비)',
  caseSensitive: false,
);
final RegExp _academicPattern = RegExp(
  r'(발표|시험|과제|논문|수업|강의|학사|슬라이드|퀴즈|세미나)',
  caseSensitive: false,
);
final RegExp _medicalPattern = RegExp(
  r'(병원|치과|검진|예약|진료|약국)',
  caseSensitive: false,
);
final RegExp _workPattern = RegExp(
  r'(회의|미팅|출장|면접|보고|리뷰|스프린트)',
  caseSensitive: false,
);

/// Classifies a [TodoSchedule] into an [UpcomingKeywordCategory] by keyword/calendar.
UpcomingKeywordCategory classifyUpcomingKeyword(
  TodoSchedule item, {
  String? calendarSummary,
  bool isRecurringSeries = false,
}) {
  if (isBirthdaySchedule(item, calendarSummary: calendarSummary)) {
    return UpcomingKeywordCategory.birthday;
  }
  final text = '${item.title} ${item.repeatRule}';
  if (_financePattern.hasMatch(text)) {
    return UpcomingKeywordCategory.finance;
  }
  if (_academicPattern.hasMatch(text)) {
    return UpcomingKeywordCategory.academic;
  }
  if (_medicalPattern.hasMatch(text)) {
    return UpcomingKeywordCategory.medical;
  }
  if (_workPattern.hasMatch(text)) {
    return UpcomingKeywordCategory.work;
  }
  if (isRecurringSeries || item.repeatRule.trim().isNotEmpty) {
    return UpcomingKeywordCategory.recurring;
  }
  return item.type == TodoType.todo
      ? UpcomingKeywordCategory.todoGeneral
      : UpcomingKeywordCategory.scheduleGeneral;
}

/// Builds deduplicated, past-filtered, keyword-bundled upcoming items for Home.
UpcomingBundleSummary buildUpcomingHomeBundles({
  required List<TodoSchedule> allTodos,
  required DateTime nowLocal,
  Map<String, String> calendarSummariesById = const {},
}) {
  final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
  final active = allTodos
      .where((t) => !t.isDeleted && t.type != TodoType.habit && !t.isCompleted)
      .toList();

  final rawTodos = active.where((t) => t.type == TodoType.todo).toList();
  final rawSchedules = active
      .where((t) => t.type == TodoType.schedule)
      .toList();

  // 1. Deduplicate actionable TodoType.todo items by normalized title.
  final todoGroups = <String, List<TodoSchedule>>{};
  for (final t in rawTodos) {
    if (t.externalSource != null && t.dueAtUtc != null) {
      final localDue = t.dueAtUtc!.toLocal();
      if (localDue.isBefore(todayStart.subtract(const Duration(days: 7)))) {
        continue;
      }
    }
    final norm = _norm(t.title);
    todoGroups
        .putIfAbsent('${t.externalCalendarId ?? 'local'}|$norm', () => [])
        .add(t);
  }

  final todoEntries = <UpcomingBundledItem>[];
  for (final entry in todoGroups.entries) {
    final list = List<TodoSchedule>.from(entry.value)..sort(_compareByDue);
    final upcoming = list
        .where((t) => isUpcomingSchedule(t, nowLocal))
        .toList();
    final primary = upcoming.isNotEmpty ? upcoming.first : list.last;
    final kw = classifyUpcomingKeyword(primary);
    final dueLabel = _formatTodoDueLabel(primary, todayStart);
    todoEntries.add(
      UpcomingBundledItem(
        key: 'todo:${entry.key}',
        title: primary.title,
        subtitle: '$dueLabel · ${kw.label}',
        badgeText: list.length > 1 ? '${list.length}회' : null,
        keyword: kw,
        primaryItem: primary,
        bundledItems: upcoming.isNotEmpty ? upcoming : list,
        showCheckbox: true,
      ),
    );
  }
  todoEntries.sort((a, b) => _compareByDue(a.primaryItem, b.primaryItem));

  // 2. Group upcoming TodoType.schedule via calendar_schedule_grouping.dart.
  final scheduleGroups = buildScheduleSeriesGroups(
    allSchedules: rawSchedules,
    nowLocal: nowLocal,
    calendarSummariesById: calendarSummariesById,
  );

  final nearSchedules = <UpcomingBundledItem>[];
  final distantBirthdays = <ScheduleSeriesGroup>[];
  final distantByKeyword =
      <UpcomingKeywordCategory, List<ScheduleSeriesGroup>>{};

  for (final g in scheduleGroups) {
    final next = g.nextOccurrence;
    final kw = classifyUpcomingKeyword(
      next,
      calendarSummary: g.calendarSummary,
      isRecurringSeries: g.category.isRecurring || g.occurrences.length > 1,
    );
    final daysAway = _daysFromToday(next, todayStart);

    if (kw == UpcomingKeywordCategory.birthday) {
      if (daysAway <= 7) {
        nearSchedules.add(_fromScheduleGroup(g, kw));
      } else {
        distantBirthdays.add(g);
      }
      continue;
    }

    if (daysAway > 14 &&
        (kw == UpcomingKeywordCategory.finance ||
            kw == UpcomingKeywordCategory.academic ||
            kw == UpcomingKeywordCategory.medical ||
            kw == UpcomingKeywordCategory.work)) {
      distantByKeyword.putIfAbsent(kw, () => []).add(g);
      continue;
    }

    nearSchedules.add(_fromScheduleGroup(g, kw));
  }

  final distantClusters = <UpcomingBundledItem>[];
  if (distantBirthdays.length >= 2) {
    distantClusters.add(
      _clusterFromGroups(
        key: 'cluster:birthday',
        groups: distantBirthdays,
        keyword: UpcomingKeywordCategory.birthday,
        badgePrefix: '생일',
      ),
    );
  } else {
    for (final g in distantBirthdays) {
      distantClusters.add(
        _fromScheduleGroup(g, UpcomingKeywordCategory.birthday),
      );
    }
  }

  for (final entry in distantByKeyword.entries) {
    if (entry.value.length >= 3) {
      distantClusters.add(
        _clusterFromGroups(
          key: 'cluster:${entry.key.name}',
          groups: entry.value,
          keyword: entry.key,
          badgePrefix: entry.key.label,
        ),
      );
    } else {
      for (final g in entry.value) {
        distantClusters.add(_fromScheduleGroup(g, entry.key));
      }
    }
  }

  nearSchedules.sort((a, b) => _compareByDue(a.primaryItem, b.primaryItem));
  distantClusters.sort((a, b) => _compareByDue(a.primaryItem, b.primaryItem));

  return UpcomingBundleSummary(
    entries: [...todoEntries, ...nearSchedules, ...distantClusters],
    activeTodoCount: todoEntries.length,
    upcomingScheduleSeriesCount: scheduleGroups.length,
  );
}

/// Deduplicates incomplete `TodoType.todo` items for Calendar's `할일` tab.
List<UpcomingBundledItem> buildDeduplicatedTodoList({
  required List<TodoSchedule> todos,
  required DateTime nowLocal,
}) {
  final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
  final active = todos
      .where((t) => !t.isDeleted && t.type == TodoType.todo)
      .toList();

  final grouped = <String, List<TodoSchedule>>{};
  for (final t in active) {
    final prefix = t.isCompleted ? 'done' : 'todo';
    grouped
        .putIfAbsent(
          '$prefix|${t.externalCalendarId ?? 'local'}|${_norm(t.title)}',
          () => [],
        )
        .add(t);
  }

  final out = <UpcomingBundledItem>[];
  for (final entry in grouped.entries) {
    final list = List<TodoSchedule>.from(entry.value)..sort(_compareByDue);
    final upcoming = list
        .where((t) => isUpcomingSchedule(t, nowLocal))
        .toList();
    final primary = upcoming.isNotEmpty ? upcoming.first : list.last;
    final kw = classifyUpcomingKeyword(primary);
    out.add(
      UpcomingBundledItem(
        key: 'cal_todo:${entry.key}',
        title: primary.title,
        subtitle: '${_formatTodoDueLabel(primary, todayStart)} · ${kw.label}',
        badgeText: list.length > 1 ? '${list.length}회' : null,
        keyword: kw,
        primaryItem: primary,
        bundledItems: list,
        showCheckbox: true,
      ),
    );
  }
  out.sort((a, b) {
    if (a.primaryItem.isCompleted != b.primaryItem.isCompleted) {
      return a.primaryItem.isCompleted ? 1 : -1;
    }
    return _compareByDue(a.primaryItem, b.primaryItem);
  });
  return out;
}

/// Shows a bottom sheet listing all bundled occurrences inside [item].
void showUpcomingBundleDetailSheet(
  BuildContext context,
  UpcomingBundledItem item, {
  VoidCallback? onOpenCalendar,
}) {
  final cs = Theme.of(context).colorScheme;
  final tt = Theme.of(context).textTheme;
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, TdaySpace.s8, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(item.keyword.icon, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    item.title,
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (item.badgeText != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(TdayRadius.full),
                    ),
                    child: Text(
                      item.badgeText!,
                      style: tt.labelSmall?.copyWith(
                        color: cs.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: item.bundledItems.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, idx) {
                  final occ = item.bundledItems[idx];
                  final when = formatScheduleDateTime(occ) ?? '날짜 미정';
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(item.keyword.icon, size: 18),
                    title: Text(occ.title),
                    trailing: Text(
                      when,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  );
                },
              ),
            ),
            if (onOpenCalendar != null) ...[
              const SizedBox(height: TdaySpace.s12),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onOpenCalendar();
                },
                icon: const Icon(Icons.calendar_month_outlined, size: 18),
                label: const Text('캘린더에서 전체 보기'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

UpcomingBundledItem _fromScheduleGroup(
  ScheduleSeriesGroup group,
  UpcomingKeywordCategory kw,
) {
  final next = group.nextOccurrence;
  final dateLabel = formatScheduleDateTime(next);
  final subtitleParts = <String>[
    ?dateLabel,
    if (group.calendarSummary != null && group.calendarSummary!.isNotEmpty)
      group.calendarSummary!
    else
      kw.label,
  ];
  final repeatShort = _shortRepeatLabel(group.category);
  final String? badge = group.category == ScheduleGroupCategory.birthday
      ? '생일'
      : group.occurrences.length > 1
      ? (repeatShort != null
            ? '$repeatShort · ${group.occurrences.length}회'
            : '${group.occurrences.length}회')
      : repeatShort;

  return UpcomingBundledItem(
    key: 'sched:${group.seriesKey}',
    title: group.title,
    subtitle: subtitleParts.join(' · '),
    badgeText: badge,
    keyword: kw,
    primaryItem: next,
    bundledItems: group.occurrences,
    showCheckbox: false,
  );
}

UpcomingBundledItem _clusterFromGroups({
  required String key,
  required List<ScheduleSeriesGroup> groups,
  required UpcomingKeywordCategory keyword,
  required String badgePrefix,
}) {
  final sorted = List<ScheduleSeriesGroup>.from(groups)
    ..sort((a, b) => _compareByDue(a.nextOccurrence, b.nextOccurrence));
  final first = sorted.first;
  final firstWhen = formatScheduleDateTime(first.nextOccurrence) ?? '';
  return UpcomingBundledItem(
    key: key,
    title: '${first.title} 외 ${sorted.length - 1}건',
    subtitle: firstWhen.isEmpty ? keyword.label : '가장 가까운 일정 · $firstWhen',
    badgeText: '$badgePrefix ${sorted.length}건',
    keyword: keyword,
    primaryItem: first.nextOccurrence,
    bundledItems: [for (final g in sorted) g.nextOccurrence],
    showCheckbox: false,
  );
}

String? _shortRepeatLabel(ScheduleGroupCategory category) => switch (category) {
  ScheduleGroupCategory.dailyRepeat => '매일',
  ScheduleGroupCategory.weeklyRepeat => '매주',
  ScheduleGroupCategory.biweeklyRepeat => '격주',
  ScheduleGroupCategory.monthlyRepeat => '매월',
  ScheduleGroupCategory.yearlyRepeat => '매년',
  ScheduleGroupCategory.birthday => '생일',
  ScheduleGroupCategory.general => null,
};

String _norm(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

int _daysFromToday(TodoSchedule s, DateTime todayStart) {
  final d = scheduleDisplayDate(s);
  if (d == null) return 9999;
  return d.difference(todayStart).inDays;
}

String _formatTodoDueLabel(TodoSchedule t, DateTime todayStart) {
  final due = t.dueAtUtc;
  if (due == null) return '기한 없음';
  final local = due.toLocal();
  final dueDay = DateTime(local.year, local.month, local.day);
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  if (dueDay.isBefore(todayStart)) return '기한 지남';
  if (dueDay == todayStart) return '오늘 $hh:$mm';
  if (dueDay == todayStart.add(const Duration(days: 1))) return '내일 $hh:$mm';
  return '${local.month}.${local.day} $hh:$mm';
}

int _compareByDue(TodoSchedule a, TodoSchedule b) {
  final da = a.dueAtUtc;
  final db = b.dueAtUtc;
  if (da == null && db == null) return a.title.compareTo(b.title);
  if (da == null) return 1;
  if (db == null) return -1;
  final cmp = da.compareTo(db);
  return cmp != 0 ? cmp : a.title.compareTo(b.title);
}
