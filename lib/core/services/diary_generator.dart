import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/data.dart';
import '../domain/domain.dart';
import '../platform/llm_router.dart';
import '../platform/pc_browser_history_reader.dart';
import '../platform/pc_collector_bridge.dart';
import '../utils/money_formatter.dart';
import '../utils/time_split.dart';
import 'telemetry_session_coalescer.dart';

/// Progress snapshot emitted while batch-writing multiple missing diary dates.
class BatchDiaryProgress {
  const BatchDiaryProgress({
    required this.totalCount,
    required this.completedCount,
    required this.currentIndex,
    required this.currentDateKey,
    required this.stageLabel,
    required this.overallPercent,
  });

  final int totalCount;
  final int completedCount;
  final int currentIndex;
  final String currentDateKey;
  final String stageLabel;
  final int overallPercent;
}

/// Summary returned after [DiaryGenerator.generateBatchForDates].
class BatchDiaryGenerationResult {
  const BatchDiaryGenerationResult({
    required this.generatedDateKeys,
    required this.skippedUserEditedDateKeys,
    required this.failedDateKeys,
    required this.wasCancelled,
  });

  final List<String> generatedDateKeys;
  final List<String> skippedUserEditedDateKeys;
  final List<String> failedDateKeys;
  final bool wasCancelled;
}

/// Builds a 00:00~24:00 multi-signal Korean summary (including PC/mobile
/// system telemetry logs and sleep) and generates [DailyDiary] entries via [LlmRouter].
class DiaryGenerator {
  DiaryGenerator({
    required LlmRouter router,
    PcCollectorBridge? pcCollectorBridge,
    PcBrowserHistoryReader? browserHistoryReader,
    DateTime Function()? clock,
  }) : _router = router, // ignore: prefer_initializing_formals
       _pcBridge = pcCollectorBridge, // ignore: prefer_initializing_formals
       _browserReader =
           browserHistoryReader, // ignore: prefer_initializing_formals
       _clock = clock ?? (() => DateTime.now().toUtc());

  final LlmRouter _router;
  final PcCollectorBridge? _pcBridge;
  final PcBrowserHistoryReader? _browserReader;
  final DateTime Function() _clock;

  static const String systemPrompt =
      '당신은 사용자의 하루 기록과 기기 시스템 로그를 바탕으로 자연스러운 한국어 일기를 작성하는 도우미입니다.\n'
      '- 입력에는 PC 시스템(전원·절전·프로그램·미디어·브라우저) 로그, 모바일 앱·미디어 사용 로그, 수면 기록, 일과 활동, 지출, 일정/할 일, 메모, 방문 장소, 음성 전사가 포함될 수 있습니다.\n'
      '- 반드시 1인칭("나는", "오늘") 시점으로 따뜻하고 자연스러운 회고체 일기를 작성하세요.\n'
      '- 실행 파일명(.exe)이나 로그 표 형식을 그대로 나열하지 말고 실제 하루의 흐름으로 풀어 쓰세요.\n'
      '- 제공된 기록 외의 사실은 절대 지어내지 마세요.\n'
      '- 카드번호, 계좌번호, 전화번호, URL, 토큰 등 민감한 식별정보는 절대 포함하지 마세요.\n'
      '- 3~6개의 짧은 문단으로 구성하세요.';

  /// Formats `yyyy-MM-dd` from a local [DateTime].
  static String dateKeyOf(DateTime localDate) => formatDateKey(localDate);

  /// Queries Windows EventLog power events, queued foreground/AFK sessions, and
  /// opt-in Chromium title backfill across `[startLocal, endLocal)`.
  Future<int> refreshPcTelemetryRange({
    required TdayStore store,
    required DateTime startLocal,
    required DateTime endLocal,
  }) async {
    final pcBridge = _pcBridge;
    if (pcBridge == null || !store.appSettings.pcActivityTelemetryEnabled) {
      return 0;
    }
    final rangeStart = DateTime(
      startLocal.year,
      startLocal.month,
      startLocal.day,
    );
    final rangeEnd = endLocal.isAfter(rangeStart)
        ? endLocal
        : rangeStart.add(const Duration(days: 1));
    final queryStartUtc = rangeStart.subtract(const Duration(hours: 6)).toUtc();
    final queryEndUtc = rangeEnd.toUtc();
    final collected = <DeviceActivitySession>[];

    final powerEvents = await pcBridge.queryPowerEvents(
      startUtcMs: queryStartUtc.millisecondsSinceEpoch,
      endUtcMs: queryEndUtc.millisecondsSinceEpoch,
    );
    collected.addAll(powerEvents);

    final liveSessions = await pcBridge.drainPcActivitySessions();
    collected.addAll(liveSessions);

    if (_browserReader != null &&
        store.appSettings.pcBrowserHistoryBackfillEnabled) {
      final browserSessions = await _browserReader.readSessions(
        enabled: true,
        startUtcMs: rangeStart.toUtc().millisecondsSinceEpoch,
        endUtcMs: queryEndUtc.millisecondsSinceEpoch,
      );
      collected.addAll(browserSessions);
    }

    if (collected.isEmpty) return 0;
    final coalesced = TelemetrySessionCoalescer.coalesce(collected);
    if (coalesced.isEmpty) return 0;
    store.upsertDeviceActivitySessions(coalesced);
    store.pruneOldDeviceActivitySessions(retainDays: 60);
    return coalesced.length;
  }

  /// Generates and persists a [DailyDiary] for [localDate], preserving user-edited
  /// diaries by placing new AI output into `pendingAiDraftText`.
  Future<DailyDiary> generateForDate({
    required TdayStore store,
    required DateTime localDate,
    AiProgressCallback? onProgress,
    bool skipTelemetryRefresh = false,
  }) async {
    final dayStart = DateTime(localDate.year, localDate.month, localDate.day);
    if (!skipTelemetryRefresh) {
      onProgress?.call(
        const AiProcessProgress(percent: 8, stageLabel: '시스템 로그 및 기록 수집 중...'),
      );
      await refreshPcTelemetryRange(
        store: store,
        startLocal: dayStart,
        endLocal: dayStart.add(const Duration(days: 1)),
      );
    }
    onProgress?.call(
      const AiProcessProgress(percent: 16, stageLabel: '하루 기록 정리 중...'),
    );
    final dateKey = dateKeyOf(dayStart);
    final summary = buildDaySummary(store: store, localDate: dayStart);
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
          '날짜: $dateKey\n\n오늘의 시스템 로그 및 기록:\n$summary\n\n위 기록을 바탕으로 오늘의 일기를 작성해 주세요.',
      heuristicFallback: () => _buildHeuristicDiary(store, dayStart, dateKey),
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
      createdAtUtc: _clock().toUtc(),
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

  /// Sequentially generates diaries for [dates], refreshing PC telemetry once.
  Future<BatchDiaryGenerationResult> generateBatchForDates({
    required TdayStore store,
    required List<DateTime> dates,
    void Function(BatchDiaryProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final normalized = <String, DateTime>{};
    for (final d in dates) {
      final local = DateTime(d.year, d.month, d.day);
      normalized[dateKeyOf(local)] = local;
    }
    final ordered = normalized.values.toList()..sort();
    if (ordered.isEmpty) {
      return const BatchDiaryGenerationResult(
        generatedDateKeys: [],
        skippedUserEditedDateKeys: [],
        failedDateKeys: [],
        wasCancelled: false,
      );
    }

    onProgress?.call(
      BatchDiaryProgress(
        totalCount: ordered.length,
        completedCount: 0,
        currentIndex: 1,
        currentDateKey: dateKeyOf(ordered.first),
        stageLabel: 'PC 시스템 로그 불러오는 중...',
        overallPercent: 4,
      ),
    );
    await refreshPcTelemetryRange(
      store: store,
      startLocal: ordered.first,
      endLocal: ordered.last.add(const Duration(days: 1)),
    );

    final generated = <String>[];
    final skipped = <String>[];
    final failed = <String>[];
    var cancelled = false;

    for (var i = 0; i < ordered.length; i++) {
      if (isCancelled?.call() == true) {
        cancelled = true;
        break;
      }
      final day = ordered[i];
      final key = dateKeyOf(day);
      final existing = store.diaryForDate(key);
      if (existing != null && existing.isUserEdited) {
        skipped.add(key);
        continue;
      }
      final basePct = 5 + ((i * 95) / ordered.length).round();
      onProgress?.call(
        BatchDiaryProgress(
          totalCount: ordered.length,
          completedCount: i,
          currentIndex: i + 1,
          currentDateKey: key,
          stageLabel: '일기 작성 중...',
          overallPercent: basePct,
        ),
      );
      try {
        await generateForDate(
          store: store,
          localDate: day,
          skipTelemetryRefresh: true,
          onProgress: (p) {
            final scaled =
                basePct + ((p.percent * 95) / (ordered.length * 100)).round();
            onProgress?.call(
              BatchDiaryProgress(
                totalCount: ordered.length,
                completedCount: i,
                currentIndex: i + 1,
                currentDateKey: key,
                stageLabel: p.stageLabel,
                overallPercent: scaled.clamp(1, 99),
              ),
            );
          },
        );
        generated.add(key);
      } catch (_) {
        // Keep processing remaining checked dates even if one fails.
        failed.add(key);
      }
    }

    onProgress?.call(
      BatchDiaryProgress(
        totalCount: ordered.length,
        completedCount: ordered.length,
        currentIndex: ordered.length,
        currentDateKey: dateKeyOf(ordered.last),
        stageLabel: cancelled ? '작성 중단됨' : '일괄 작성 완료',
        overallPercent: 100,
      ),
    );
    return BatchDiaryGenerationResult(
      generatedDateKeys: generated,
      skippedUserEditedDateKeys: skipped,
      failedDateKeys: failed,
      wasCancelled: cancelled,
    );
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
    var hasSleepBlock = false;
    for (final a in store.activities) {
      if (a.isDeleted) continue;
      final split = splitActivityByDay(a, useLocal: true);
      final mins = split[startLocal] ?? 0;
      if (mins <= 0) continue;
      if (a.categoryId == 'cat_sleep') hasSleepBlock = true;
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

    final digest = TelemetrySessionCoalescer.buildCompactDigestForDate(
      store.deviceActivitySessionsForDate(startLocal),
      startLocal,
    );
    for (final s in digest) {
      events.add(_formatTelemetryEvent(s));
    }

    if (!hasSleepBlock) {
      for (final c in store.sleepCandidatesForDate(startLocal)) {
        final sLocal = c.startUtc.toLocal();
        final eLocal = c.endUtc.toLocal();
        events.add(
          _ChronoEvent(
            time: sLocal,
            line:
                '[${_hhmm(sLocal)}~${_hhmm(eLocal)} | 수면] 추정 수면 (${c.durationMinutes}분)',
          ),
        );
      }
    }

    var totalExpense = 0;
    for (final p in store.payments) {
      if (p.isDeleted || p.isCancelled || p.isIncome) continue;
      if (!inDay(p.timestampUtc)) continue;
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

    for (final v in store.locationVisits.where((v) => inDay(v.arrivedAtUtc))) {
      final localTs = v.arrivedAtUtc.toLocal();
      events.add(
        _ChronoEvent(
          time: localTs,
          line: '[${_hhmm(localTs)} | 장소] ${v.placeName}',
        ),
      );
    }
    for (final s in store.voiceTranscripts.where((s) => s.dateKey == dateKey)) {
      final localTs = s.startedAtUtc.toLocal();
      events.add(
        _ChronoEvent(time: localTs, line: '[${_hhmm(localTs)} | 음성] ${s.text}'),
      );
    }
    for (final n in store.quickNotes) {
      if (n.isDeleted || !inDay(n.createdAtUtc)) continue;
      final localTs = n.createdAtUtc.toLocal();
      events.add(
        _ChronoEvent(
          time: localTs,
          line: '[${_hhmm(localTs)} | 메모] ${n.content}',
        ),
      );
    }
    for (final t in store.todos) {
      if (t.dueAtUtc == null || !inDay(t.dueAtUtc!)) continue;
      final localTs = t.dueAtUtc!.toLocal();
      final mark = t.isCompleted ? '완료' : '미완료';
      events.add(
        _ChronoEvent(
          time: localTs,
          line: '[${_hhmm(localTs)} | 할 일] ${t.title} ($mark)',
        ),
      );
    }

    if (events.isEmpty) return '기록된 활동, 지출, 메모가 없습니다.';
    events.sort((a, b) => a.time.compareTo(b.time));
    final buf = StringBuffer();
    if (totalExpense > 0) buf.writeln('[지출 합계 $totalExpense원]');
    for (final e in events) {
      buf.writeln(e.line);
    }
    return buf.toString().trim();
  }

  _ChronoEvent _formatTelemetryEvent(DeviceActivitySession s) {
    final sLocal = s.startedAtUtc.toLocal();
    final eLocal = s.endedAtUtc.toLocal();
    final isPc = s.devicePlatform == DevicePlatform.windows;
    final tag = switch (s.kind) {
      ActivitySessionKind.powerState => isPc ? 'PC 시스템' : '모바일 화면',
      ActivitySessionKind.afkIdle => isPc ? 'PC 자리비움' : '모바일 대기',
      ActivitySessionKind.mediaPlayback => isPc ? 'PC 미디어' : '모바일 미디어',
      ActivitySessionKind.browserHistory => 'PC 브라우저',
      ActivitySessionKind.windowFocus => 'PC 프로그램',
      ActivitySessionKind.appUsage => '모바일 앱',
    };
    final detail = s.detailTitle;
    final label = (detail != null && detail.isNotEmpty && detail != s.appLabel)
        ? '${s.appLabel} - $detail'
        : s.appLabel;
    if (s.kind == ActivitySessionKind.powerState) {
      return _ChronoEvent(
        time: sLocal,
        line: '[${_hhmm(sLocal)} | $tag] $label',
      );
    }
    final mins = (s.durationSeconds / 60).ceil().clamp(1, 1440);
    return _ChronoEvent(
      time: sLocal,
      line: '[${_hhmm(sLocal)}~${_hhmm(eLocal)} | $tag] $label ($mins분)',
    );
  }

  String _buildHeuristicDiary(
    TdayStore store,
    DateTime startLocal,
    String dateKey,
  ) {
    final endLocal = startLocal.add(const Duration(days: 1));
    bool inDay(DateTime utc) {
      final l = utc.toLocal();
      return !l.isBefore(startLocal) && l.isBefore(endLocal);
    }

    final digest = TelemetrySessionCoalescer.buildCompactDigestForDate(
      store.deviceActivitySessionsForDate(startLocal),
      startLocal,
    );
    final pcAppMins = <String, int>{};
    final mobileAppMins = <String, int>{};
    DateTime? firstPcPower;
    for (final s in digest) {
      if (s.devicePlatform == DevicePlatform.windows) {
        if (s.kind == ActivitySessionKind.powerState) {
          if (firstPcPower == null ||
              s.startedAtUtc.toLocal().isBefore(firstPcPower)) {
            firstPcPower = s.startedAtUtc.toLocal();
          }
        } else if (s.kind != ActivitySessionKind.afkIdle) {
          final m = (s.durationSeconds / 60).ceil();
          pcAppMins[s.appLabel] = (pcAppMins[s.appLabel] ?? 0) + m;
        }
      } else if (s.kind != ActivitySessionKind.powerState &&
          s.kind != ActivitySessionKind.afkIdle) {
        final m = (s.durationSeconds / 60).ceil();
        mobileAppMins[s.appLabel] = (mobileAppMins[s.appLabel] ?? 0) + m;
      }
    }

    final acts = store.activities
        .where(
          (a) =>
              !a.isDeleted &&
              (splitActivityByDay(a, useLocal: true)[startLocal] ?? 0) > 0,
        )
        .toList();
    final expenses = store.payments
        .where(
          (p) =>
              !p.isDeleted &&
              !p.isCancelled &&
              !p.isIncome &&
              p.effectiveAmount > 0 &&
              inDay(p.timestampUtc),
        )
        .toList();
    final visits = store.locationVisits
        .where((v) => inDay(v.arrivedAtUtc))
        .toList();
    final voices = store.voiceTranscripts
        .where((s) => s.dateKey == dateKey)
        .toList();
    final notes = store.quickNotes
        .where((n) => !n.isDeleted && inDay(n.createdAtUtc))
        .toList();
    final todos = store.todos
        .where((t) => t.dueAtUtc != null && inDay(t.dueAtUtc!))
        .toList();

    final paragraphs = <String>[];
    if (pcAppMins.isNotEmpty || firstPcPower != null) {
      final topPc = pcAppMins.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final appText = topPc
          .take(3)
          .map((e) => '${e.key}(${e.value}분)')
          .join(', ');
      final wakeText = firstPcPower != null
          ? '${_hhmm(firstPcPower)}쯤 PC를 켜고 하루를 시작했다. '
          : '';
      paragraphs.add(
        appText.isNotEmpty
            ? '${wakeText}PC에서는 주로 $appText 등을 사용하며 시간을 보냈다.'
            : '${wakeText}PC 시스템 기록이 남아 있어 하루의 흐름을 확인할 수 있었다.',
      );
    }
    if (mobileAppMins.isNotEmpty) {
      final topMob = mobileAppMins.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final mobText = topMob
          .take(3)
          .map((e) => '${e.key}(${e.value}분)')
          .join(', ');
      paragraphs.add('휴대폰에서는 $mobText 위주로 앱을 사용했다.');
    }
    if (acts.isNotEmpty) {
      final titles = acts.take(4).map((a) => a.title).join(', ');
      paragraphs.add('기록된 일과로는 $titles 등이 있었다.');
    }
    if (expenses.isNotEmpty) {
      final total = expenses.fold<int>(0, (sum, p) => sum + p.effectiveAmount);
      final merchants = expenses.take(3).map((p) => p.merchant).join(', ');
      paragraphs.add('지출은 $merchants 등 총 ${formatKrw(total)}을 사용했다.');
    }
    if (visits.isNotEmpty || voices.isNotEmpty || notes.isNotEmpty) {
      final voiceExcerpt = voices
          .map((v) => v.text.trim())
          .where((t) => t.isNotEmpty)
          .take(2)
          .map((t) => '"$t"')
          .join(', ');
      final parts = <String>[
        if (visits.isNotEmpty)
          '방문 장소는 ${visits.take(2).map((v) => v.placeName).join(', ')}',
        if (notes.isNotEmpty) '남긴 메모는 "${notes.first.content}"',
        if (voiceExcerpt.isNotEmpty) '음성 기록은 $voiceExcerpt',
      ];
      paragraphs.add('${parts.join(', ')}이었다.');
    }
    if (todos.isNotEmpty) {
      final done = todos.where((t) => t.isCompleted).length;
      paragraphs.add('할 일 ${todos.length}건 중 $done건을 마무리했다.');
    }

    if (paragraphs.isEmpty) {
      return '$dateKey 오늘은 아직 기록된 시스템 로그나 활동 내역이 없다.\n\n'
          '하루를 돌아보며 작은 메모나 일정을 남겨두면 더 풍성한 일기를 만들 수 있다.';
    }
    return '$dateKey 오늘의 하루를 시스템 로그와 기록을 바탕으로 정리해 보았다.\n\n'
        '${paragraphs.join('\n\n')}\n\n'
        '오늘 하루도 차근차근 기록을 남기며 마무리했다.';
  }

  static String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

class _ChronoEvent {
  const _ChronoEvent({required this.time, required this.line});
  final DateTime time;
  final String line;
}

final diaryGeneratorProvider = Provider<DiaryGenerator>(
  (ref) => DiaryGenerator(
    router: ref.watch(llmRouterProvider),
    pcCollectorBridge: ref.watch(pcCollectorBridgeProvider),
    browserHistoryReader: ref.watch(pcBrowserHistoryReaderProvider),
  ),
);
