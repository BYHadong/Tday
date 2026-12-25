import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/llm_router.dart';
import '../../../core/utils/time_split.dart';

/// Builds a structured 00:00~24:00 chronological Korean prompt for a calendar
/// date and generates a [DailyDiary] via [LlmRouter].
class DiaryGenerator {
  DiaryGenerator({required LlmRouter router})
    : _router = router; // ignore: prefer_initializing_formals

  final LlmRouter _router;

  static const String systemPrompt =
      '당신은 사용자의 하루 기록을 바탕으로 자연스러운 한국어 일기를 작성하는 도우미입니다.\n'
      '- 반드시 1인칭("나는", "오늘") 시점으로 작성하세요.\n'
      '- 제공된 활동, 지출, 일정/할 일, 메모, 방문 장소, 음성 전사 외의 사실은 절대 지어내지 마세요.\n'
      '- 카드번호, 계좌번호, 전화번호 등 민감한 식별정보는 절대 포함하지 마세요.\n'
      '- 지출 내역이나 시간 사용의 핵심 포인트를 자연스럽게 녹여 쓰세요.\n'
      '- 3~6개의 짧은 문단으로 구성하세요.';

  /// Formats `yyyy-MM-dd` from a local [DateTime].
  static String dateKeyOf(DateTime localDate) => formatDateKey(localDate);

  /// Generates and persists a [DailyDiary] for [localDate], preserving user-edited
  /// diaries by placing new AI output into `pendingAiDraftText`.
  Future<DailyDiary> generateForDate({
    required TdayStore store,
    required DateTime localDate,
    AiProgressCallback? onProgress,
  }) async {
    onProgress?.call(
      const AiProcessProgress(percent: 10, stageLabel: '오늘의 기록 수집 중...'),
    );
    final dateKey = dateKeyOf(localDate);
    final summary = buildDaySummary(store: store, localDate: localDate);
    final dayChunks = store.voiceChunks
        .where((c) => formatDateKey(c.startedAtUtc.toLocal()) == dateKey)
        .map((c) => c.id)
        .toList();
    final daySegs = store.voiceTranscripts
        .where((s) => s.dateKey == dateKey)
        .map((s) => s.id)
        .toList();
    final fingerprint = VoiceDeletionPolicy.diaryFingerprint(
      dateKey: dateKey,
      chunkIds: dayChunks,
      segmentIds: daySegs,
    );

    final result = await _router.generateText(
      systemPrompt: systemPrompt,
      userPrompt:
          '날짜: $dateKey\n\n오늘의 기록:\n$summary\n\n위 기록을 바탕으로 오늘의 일기를 작성해 주세요.',
      heuristicFallback: () => _heuristicDiary(dateKey, summary),
      temperature: 0.4,
      maxTokens: 1024,
      onProgress: onProgress,
    );

    onProgress?.call(
      const AiProcessProgress(percent: 94, stageLabel: '일기 저장 중...'),
    );
    final existing = store.diaryForDate(dateKey);
    final diary = DailyDiary(
      dateKey: dateKey,
      text: result.text,
      engine: result.engineLabel,
      model: result.model,
      createdAtUtc: DateTime.now().toUtc(),
      isUserEdited: false,
      sourceFingerprint: fingerprint,
    );
    store.saveDailyDiary(diary);
    onProgress?.call(
      const AiProcessProgress(percent: 100, stageLabel: '일기 작성 완료'),
    );
    if (existing != null && existing.isUserEdited) {
      return store.diaryForDate(dateKey) ?? diary;
    }
    return diary;
  }

  /// Builds a 00:00~24:00 chronological text summary of all records on [localDate].
  String buildDaySummary({
    required TdayStore store,
    required DateTime localDate,
  }) {
    final startLocal = DateTime(localDate.year, localDate.month, localDate.day);
    final endLocal = startLocal.add(const Duration(days: 1));
    final dateKey = dateKeyOf(startLocal);

    bool inDay(DateTime utc) {
      final local = utc.toLocal();
      return !local.isBefore(startLocal) && local.isBefore(endLocal);
    }

    final events = <_ChronoEvent>[];

    // 1. Activities with midnight splitting
    for (final a in store.activities) {
      final split = splitActivityByDay(a, useLocal: true);
      final mins = split[startLocal] ?? 0;
      if (mins <= 0) continue;
      final localStart = a.startUtc.toLocal();
      final displayTime = localStart.isBefore(startLocal)
          ? startLocal
          : localStart;
      events.add(
        _ChronoEvent(
          time: displayTime,
          line: '[${_hhmm(displayTime)} | 활동] ${a.title} ($mins분)',
        ),
      );
    }

    // 2. Payments using effectiveAmount (excluding cancelled/income)
    final payments = store.payments
        .where((p) => !p.isCancelled && !p.isIncome && inDay(p.timestampUtc))
        .toList();
    var totalExpense = 0;
    for (final p in payments) {
      final eff = p.effectiveAmount;
      if (eff <= 0) continue;
      totalExpense += eff;
      final localTs = p.timestampUtc.toLocal();
      events.add(
        _ChronoEvent(
          time: localTs,
          line: '[${_hhmm(localTs)} | 지출] ${p.merchant}: $eff원',
        ),
      );
    }

    // 3. Location visits
    for (final v in store.locationVisits.where((v) => inDay(v.arrivedAtUtc))) {
      final localTs = v.arrivedAtUtc.toLocal();
      events.add(
        _ChronoEvent(
          time: localTs,
          line: '[${_hhmm(localTs)} | 장소] ${v.placeName}',
        ),
      );
    }

    // 4. Voice transcript segments
    for (final s in store.voiceTranscripts.where((s) => s.dateKey == dateKey)) {
      final localTs = s.startedAtUtc.toLocal();
      events.add(
        _ChronoEvent(time: localTs, line: '[${_hhmm(localTs)} | 음성] ${s.text}'),
      );
    }

    // 5. Quick notes
    for (final n in store.quickNotes.where((n) => inDay(n.createdAtUtc))) {
      final localTs = n.createdAtUtc.toLocal();
      events.add(
        _ChronoEvent(
          time: localTs,
          line: '[${_hhmm(localTs)} | 메모] ${n.content}',
        ),
      );
    }

    // 6. Todos
    final todos = store.todos
        .where((t) => t.dueAtUtc != null && inDay(t.dueAtUtc!))
        .toList();
    for (final t in todos) {
      final localTs = t.dueAtUtc!.toLocal();
      final mark = t.isCompleted ? '완료' : '미완료';
      events.add(
        _ChronoEvent(
          time: localTs,
          line: '[${_hhmm(localTs)} | 할 일] ${t.title} ($mark)',
        ),
      );
    }

    if (events.isEmpty) {
      return '기록된 활동, 지출, 메모가 없습니다.';
    }

    events.sort((a, b) => a.time.compareTo(b.time));
    final buf = StringBuffer();
    if (totalExpense > 0) {
      buf.writeln('[지출 합계 $totalExpense원]');
    }
    for (final e in events) {
      buf.writeln(e.line);
    }
    return buf.toString().trim();
  }

  static String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  String _heuristicDiary(String dateKey, String summary) {
    if (summary == '기록된 활동, 지출, 메모가 없습니다.') {
      return '$dateKey 오늘은 아직 기록된 활동이나 지출이 없다.\n\n'
          '하루를 돌아보며 작은 메모나 일정을 남겨두면 더 풍성한 일기를 만들 수 있다.';
    }
    return '$dateKey 오늘의 기록을 정리해 보았다.\n\n$summary\n\n'
        '오늘 하루도 차근차근 기록을 남기며 마무리했다.';
  }
}

class _ChronoEvent {
  const _ChronoEvent({required this.time, required this.line});
  final DateTime time;
  final String line;
}

final diaryGeneratorProvider = Provider<DiaryGenerator>(
  (ref) => DiaryGenerator(router: ref.watch(llmRouterProvider)),
);
