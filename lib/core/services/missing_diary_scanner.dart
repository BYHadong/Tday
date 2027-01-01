import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import '../data/data.dart';
import '../domain/domain.dart';
import '../utils/time_split.dart';
import 'telemetry_session_coalescer.dart';

/// Returns `true` only on native desktop operating systems (Windows/macOS/Linux).
///
/// Used to strictly gate PC-only local LLM diary authoring and missing-diary
/// batch UI so mobile devices (including wide foldables/tablets) never show it.
bool isPcDesktopPlatform({
  TargetPlatform? platformOverride,
  bool? isWebOverride,
}) {
  if (isWebOverride ?? kIsWeb) return false;
  return switch (platformOverride ?? defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => true,
    _ => false,
  };
}

/// Summary of signals available on a past/current date that has no diary yet.
class MissingDiaryDayInfo {
  const MissingDiaryDayInfo({
    required this.dateLocal,
    required this.dateKey,
    required this.pcLogCount,
    required this.mobileLogCount,
    required this.activityCount,
    required this.paymentCount,
    required this.otherSignalCount,
  });

  final DateTime dateLocal;
  final String dateKey;
  final int pcLogCount;
  final int mobileLogCount;
  final int activityCount;
  final int paymentCount;
  final int otherSignalCount;

  /// Total count of distinct signal entries available for diary generation.
  int get totalSignalCount =>
      pcLogCount +
      mobileLogCount +
      activityCount +
      paymentCount +
      otherSignalCount;

  /// Whether at least one telemetry log or user record exists on this date.
  bool get hasLogs => totalSignalCount > 0;

  /// Concise Korean breakdown of signals detected on this date.
  String toSourceSummaryLabel() {
    if (!hasLogs) {
      return '저장된 기록 없음 (작성 시 PC 시스템 로그 조회)';
    }
    final parts = <String>[
      if (pcLogCount > 0) 'PC 로그 $pcLogCount건',
      if (mobileLogCount > 0) '모바일 로그 $mobileLogCount건',
      if (activityCount > 0) '일과 $activityCount건',
      if (paymentCount > 0) '지출 $paymentCount건',
      if (otherSignalCount > 0) '기타 기록 $otherSignalCount건',
    ];
    return parts.join(' · ');
  }
}

/// Scans [TdayStore] for unwritten diary dates and builds Korean summary labels.
abstract final class MissingDiaryScanner {
  /// Returns `true` when [dateKey] has a saved non-empty [DailyDiary].
  static bool hasWrittenDiary(TdayStore store, String dateKey) {
    final diary = store.diaryForDate(dateKey);
    return diary != null && diary.text.trim().isNotEmpty;
  }

  /// Set of all `yyyy-MM-dd` keys that have a saved non-empty [DailyDiary].
  static Set<String> writtenDiaryDateKeys(TdayStore store) => {
    for (final d in store.dailyDiaries)
      if (d.text.trim().isNotEmpty) d.dateKey,
  };

  /// Counts available telemetry logs and user records on [localDate].
  static MissingDiaryDayInfo inspectDate({
    required TdayStore store,
    required DateTime localDate,
  }) {
    final dayStart = DateTime(localDate.year, localDate.month, localDate.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final dateKey = formatDateKey(dayStart);

    bool inDay(DateTime utc) {
      final local = utc.toLocal();
      return !local.isBefore(dayStart) && local.isBefore(dayEnd);
    }

    final digest = TelemetrySessionCoalescer.buildCompactDigestForDate(
      store.deviceActivitySessionsForDate(dayStart),
      dayStart,
    );
    var pcLogCount = 0;
    var mobileLogCount = 0;
    for (final s in digest) {
      if (s.devicePlatform == DevicePlatform.windows) {
        pcLogCount += 1;
      } else {
        mobileLogCount += 1;
      }
    }

    var activityCount = 0;
    for (final a in store.activities) {
      if (a.isDeleted) continue;
      final split = splitActivityByDay(a, useLocal: true);
      if ((split[dayStart] ?? 0) > 0) {
        activityCount += 1;
      }
    }

    var paymentCount = 0;
    for (final p in store.payments) {
      if (p.isDeleted || p.isCancelled || p.isIncome) continue;
      if (p.effectiveAmount <= 0) continue;
      if (inDay(p.timestampUtc)) paymentCount += 1;
    }

    var otherSignalCount = 0;
    for (final s in store.voiceTranscripts) {
      if (s.dateKey == dateKey) otherSignalCount += 1;
    }
    for (final n in store.quickNotes) {
      if (!n.isDeleted && inDay(n.createdAtUtc)) otherSignalCount += 1;
    }
    for (final v in store.locationVisits) {
      if (inDay(v.arrivedAtUtc)) otherSignalCount += 1;
    }
    otherSignalCount += store.sleepCandidatesForDate(dayStart).length;
    for (final t in store.todos) {
      if (t.dueAtUtc != null && inDay(t.dueAtUtc!)) otherSignalCount += 1;
    }
    for (final l in store.habitLogs) {
      if (l.isCompleted && l.dateKey == dateKey) otherSignalCount += 1;
    }

    return MissingDiaryDayInfo(
      dateLocal: dayStart,
      dateKey: dateKey,
      pcLogCount: pcLogCount,
      mobileLogCount: mobileLogCount,
      activityCount: activityCount,
      paymentCount: paymentCount,
      otherSignalCount: otherSignalCount,
    );
  }

  /// Returns missing diary candidates up to [todayLocal], sorted newest-first.
  static List<MissingDiaryDayInfo> scanMissingDays({
    required TdayStore store,
    required DateTime todayLocal,
    int maxLookbackDays = 60,
    bool includeEmptyRecentDays = false,
    int emptyRecentDaysCount = 14,
    Set<String> extraIncludedDateKeys = const {},
  }) {
    final today = DateTime(todayLocal.year, todayLocal.month, todayLocal.day);
    final candidateDays = <String, DateTime>{};

    for (var i = 0; i <= maxLookbackDays; i++) {
      final day = DateTime(today.year, today.month, today.day - i);
      candidateDays[formatDateKey(day)] = day;
    }
    for (final key in extraIncludedDateKeys) {
      final parsed = parseDateKeyLocal(key);
      if (parsed == null || parsed.isAfter(today)) continue;
      candidateDays[formatDateKey(parsed)] = parsed;
    }

    final results = <MissingDiaryDayInfo>[];
    for (final entry in candidateDays.entries) {
      final key = entry.key;
      final day = entry.value;
      if (hasWrittenDiary(store, key)) continue;

      final info = inspectDate(store: store, localDate: day);
      final isExplicit = extraIncludedDateKeys.contains(key);
      final isRecentEmpty =
          includeEmptyRecentDays &&
          today.difference(day).inDays < emptyRecentDaysCount;
      if (info.hasLogs || isExplicit || isRecentEmpty) {
        results.add(info);
      }
    }

    results.sort((a, b) => b.dateLocal.compareTo(a.dateLocal));
    return results;
  }

  /// Parses `yyyy-MM-dd` into a local midnight [DateTime], or `null` if invalid.
  static DateTime? parseDateKeyLocal(String dateKey) {
    final parts = dateKey.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    return DateTime(y, m, d);
  }

  /// Formats a concise Korean headline asking whether to batch-write [dates].
  static String formatMissingHeadline(List<DateTime> dates) {
    if (dates.isEmpty) {
      return '미작성한 일기가 없습니다.';
    }
    // Sort newest-first so the headline matches the recent date chips below.
    final sorted = [for (final d in dates) DateTime(d.year, d.month, d.day)]
      ..sort((a, b) => b.compareTo(a));
    String md(DateTime d) => '${d.month}월 ${d.day}일';
    if (sorted.length == 1) {
      return '${md(sorted.first)} (1일) 일기가 미작성입니다. 작성할까요?';
    }
    if (sorted.length <= 3) {
      final joined = sorted.map(md).join(', ');
      return '$joined (총 ${sorted.length}일) 미작성 — 한 번에 작성할까요?';
    }
    return '${md(sorted[0])}, ${md(sorted[1])} 외 ${sorted.length - 2}일 '
        '(총 ${sorted.length}일) 미작성 — 한 번에 작성할까요?';
  }
}
