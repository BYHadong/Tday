import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/llm_router.dart';
import '../../../core/platform/pc_browser_history_reader.dart';
import '../../../core/platform/pc_collector_bridge.dart';
import '../../../core/services/telemetry_session_coalescer.dart';
import '../../../core/utils/time_split.dart';
import '../../home/data/diary_generator.dart';

/// Result summary returned after [TimelineAiGenerator.generateForDate].
class TimelineAiGenerationResult {
  const TimelineAiGenerationResult({
    required this.createdCount,
    required this.skippedUserEditedCount,
    required this.linkedPaymentCount,
    required this.engineLabel,
    required this.usedFallback,
  });

  final int createdCount;
  final int skippedUserEditedCount;
  final int linkedPaymentCount;
  final String engineLabel;
  final bool usedFallback;
}

/// Counts of multi-signal source records available for a specific date.
class TimelineSourceCounts {
  const TimelineSourceCounts({
    required this.mobileSessions,
    required this.pcSessions,
    required this.voiceTranscripts,
    required this.payments,
  });

  final int mobileSessions;
  final int pcSessions;
  final int voiceTranscripts;
  final int payments;

  String toKoreanSummary() =>
      '모바일 기록 $mobileSessions건 · PC 활동 $pcSessions건 · 워치 음성 $voiceTranscripts건 · 결제 $payments건 반영';
}

/// Automatically drafts chronological [ActivityBlock] timeline entries from
/// 6 fused signal streams: voice transcripts, Android app/screen/media usage,
/// Windows PC foreground/audio/AFK/power logs (+ opt-in browser titles),
/// GPS location visits, payment notifications, and sleep/notes/completed todos.
///
/// Existing non-AI blocks (`manual`, `userEdited`, `imported`) are always
/// preserved untouched.
class TimelineAiGenerator {
  TimelineAiGenerator({
    required LlmRouter router,
    DiaryGenerator? diaryGenerator,
    PcCollectorBridge? pcCollectorBridge,
    PcBrowserHistoryReader? browserHistoryReader,
    DateTime Function()? clock,
  }) : _router = router, // ignore: prefer_initializing_formals
       _diaryGenerator = diaryGenerator, // ignore: prefer_initializing_formals
       _pcBridge = pcCollectorBridge, // ignore: prefer_initializing_formals
       _browserReader =
           browserHistoryReader, // ignore: prefer_initializing_formals
       _clock = clock ?? (() => DateTime.now().toUtc());

  final LlmRouter _router;
  final DiaryGenerator? _diaryGenerator;
  final PcCollectorBridge? _pcBridge;
  final PcBrowserHistoryReader? _browserReader;
  final DateTime Function() _clock;

  static const String systemPrompt =
      '당신은 사용자의 하루 다중 신호(음성 전사, 모바일 앱·화면·미디어 기록, PC 활성 프로그램·전원·자리비움 기록, 위치 방문, 결제 알림, 수면·메모·완료된 할 일)를 시간순 매크로 타임라인 일과 블록 JSON으로 정리하는 도우미입니다.\n'
      '반드시 아래 스키마의 JSON 객체만 출력하세요 (마크다운/코드펜스/설명 금지):\n'
      '{"blocks":[{"title":"...","start":"HH:mm","end":"HH:mm","categoryId":"cat_work","note":"...","paymentIds":["..."]}]}\n'
      '허용 categoryId: cat_work, cat_study, cat_exercise, cat_sleep, cat_transport, cat_food, cat_cafe, cat_culture, cat_health, cat_other.\n'
      '매크로 블록 클러스터링 규칙:\n'
      '1) 연속된 앱/창 전환을 1~2분 단위로 쪼개지 말고, 관련된 흐름을 묶어 30분~3시간 단위의 의미 있는 활동 블록으로 통합하세요.\n'
      '2) 예: Code.exe + 터미널 + 문서 브라우저 → "개발 작업"(cat_work).\n'
      '3) 예: PC 자리 비움/절전 + 모바일 식당 결제 또는 GPS 방문 → "점심 식사"(cat_food, 해당 paymentIds 연결).\n'
      '4) 예: League of Legends.exe / 유튜브 오락 재생 → 간결한 여가 제목(cat_culture).\n'
      '5) 취침 전 모바일 유튜브/음악과 심야 화면 꺼짐 구간을 구분하여 여가와 수면을 혼동하지 마세요.\n'
      '6) [사용자 확정 일과]와 겹치는 시간은 반드시 건너뛰세요.\n'
      '7) 제공된 기록 외의 사실은 지어내지 말고, 민감한 개인식별정보(카드번호, 계좌번호, 전화번호, 토큰)는 출력하지 마세요.\n'
      '한국어로 간결하고 명확한 제목을 붙이세요.';

  static const Set<String> _validCategoryIds = {
    'cat_work',
    'cat_study',
    'cat_exercise',
    'cat_sleep',
    'cat_transport',
    'cat_food',
    'cat_cafe',
    'cat_culture',
    'cat_health',
    'cat_other',
  };

  /// Refreshes local Windows power logs, queued foreground/AFK sessions, and
  /// opt-in Chromium title backfill into [store] for [localDate].
  Future<void> refreshLocalTelemetryForDate({
    required TdayStore store,
    required DateTime localDate,
  }) async {
    final pcBridge = _pcBridge;
    if (pcBridge == null || !store.appSettings.pcActivityTelemetryEnabled) {
      return;
    }
    final dayStart = DateTime(localDate.year, localDate.month, localDate.day);
    final windowStart = dayStart.subtract(const Duration(hours: 6)).toUtc();
    final windowEnd = dayStart.add(const Duration(days: 1)).toUtc();
    final collected = <DeviceActivitySession>[];

    final powerEvents = await pcBridge.queryPowerEvents(
      startUtcMs: windowStart.millisecondsSinceEpoch,
      endUtcMs: windowEnd.millisecondsSinceEpoch,
    );
    collected.addAll(powerEvents);

    final liveSessions = await pcBridge.drainPcActivitySessions();
    collected.addAll(liveSessions);

    if (_browserReader != null &&
        store.appSettings.pcBrowserHistoryBackfillEnabled) {
      final browserSessions = await _browserReader.readSessions(
        enabled: true,
        startUtcMs: dayStart.toUtc().millisecondsSinceEpoch,
        endUtcMs: windowEnd.millisecondsSinceEpoch,
      );
      collected.addAll(browserSessions);
    }

    if (collected.isEmpty) return;
    final coalesced = TelemetrySessionCoalescer.coalesce(collected);
    store.upsertDeviceActivitySessions(coalesced);
    store.pruneOldDeviceActivitySessions(retainDays: 30);
  }

  /// Computes transparent per-signal counts for the confirmation dialog.
  static TimelineSourceCounts countSourcesForDate({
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
    final mobileCount = digest
        .where((s) => s.devicePlatform == DevicePlatform.android)
        .length;
    final pcCount = digest
        .where((s) => s.devicePlatform == DevicePlatform.windows)
        .length;
    final voiceCount = store.voiceTranscripts
        .where((s) => !s.isDeleted && s.dateKey == dateKey)
        .length;
    final paymentCount = store.payments
        .where(
          (p) =>
              !p.isDeleted &&
              !p.isCancelled &&
              !p.isIncome &&
              inDay(p.timestampUtc),
        )
        .length;

    return TimelineSourceCounts(
      mobileSessions: mobileCount,
      pcSessions: pcCount,
      voiceTranscripts: voiceCount,
      payments: paymentCount,
    );
  }

  /// Generates AI draft [ActivityBlock] entries for [localDate].
  Future<TimelineAiGenerationResult> generateForDate({
    required TdayStore store,
    required DateTime localDate,
    AiProgressCallback? onProgress,
    bool alsoGenerateDiary = false,
  }) async {
    final dayStart = DateTime(localDate.year, localDate.month, localDate.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final dateKey = formatDateKey(dayStart);

    bool inDay(DateTime utc) {
      final local = utc.toLocal();
      return !local.isBefore(dayStart) && local.isBefore(dayEnd);
    }

    onProgress?.call(
      const AiProcessProgress(
        percent: 10,
        stageLabel: '음성·기기 활동·위치·결제 기록 수집 중...',
      ),
    );

    await refreshLocalTelemetryForDate(store: store, localDate: dayStart);

    final telemetryDigest = TelemetrySessionCoalescer.buildCompactDigestForDate(
      store.deviceActivitySessionsForDate(dayStart),
      dayStart,
    );
    final mobileSessions = telemetryDigest
        .where((s) => s.devicePlatform == DevicePlatform.android)
        .toList();
    final pcSessions = telemetryDigest
        .where((s) => s.devicePlatform == DevicePlatform.windows)
        .toList();

    final voiceSegs =
        store.voiceTranscripts
            .where((s) => !s.isDeleted && s.dateKey == dateKey)
            .toList()
          ..sort((a, b) => a.startedAtUtc.compareTo(b.startedAtUtc));
    final visits =
        store.locationVisits
            .where((v) => !v.isDeleted && inDay(v.arrivedAtUtc))
            .toList()
          ..sort((a, b) => a.arrivedAtUtc.compareTo(b.arrivedAtUtc));
    final payments =
        store.payments
            .where(
              (p) =>
                  !p.isDeleted &&
                  !p.isCancelled &&
                  !p.isIncome &&
                  inDay(p.timestampUtc),
            )
            .toList()
          ..sort((a, b) => a.timestampUtc.compareTo(b.timestampUtc));
    final notes =
        store.quickNotes
            .where((n) => !n.isDeleted && inDay(n.createdAtUtc))
            .toList()
          ..sort((a, b) => a.createdAtUtc.compareTo(b.createdAtUtc));
    final todos =
        store.todos
            .where(
              (t) =>
                  !t.isDeleted &&
                  t.dueAtUtc != null &&
                  inDay(t.dueAtUtc!) &&
                  t.isCompleted,
            )
            .toList()
          ..sort((a, b) => a.dueAtUtc!.compareTo(b.dueAtUtc!));

    final existingUserBlocks = store.activities
        .where(
          (a) =>
              !a.isDeleted &&
              a.sourceVersion != SourceVersion.aiDraft &&
              a.endUtc.toLocal().isAfter(dayStart) &&
              a.startUtc.toLocal().isBefore(dayEnd),
        )
        .toList();

    final detectedSleepCandidates = store
        .sleepCandidatesForDate(dayStart)
        .where(
          (c) =>
              c.source == SleepSource.healthConnect ||
              c.source == SleepSource.sleepApi,
        )
        .toList();

    final sourceSummary = _buildSourceSummary(
      dateKey: dateKey,
      voiceSegs: voiceSegs,
      mobileSessions: mobileSessions,
      pcSessions: pcSessions,
      visits: visits,
      payments: payments,
      notes: notes,
      todos: todos,
      existingUserBlocks: existingUserBlocks,
      detectedSleepCandidates: detectedSleepCandidates,
    );

    if (voiceSegs.isEmpty &&
        mobileSessions.isEmpty &&
        pcSessions.isEmpty &&
        visits.isEmpty &&
        payments.isEmpty &&
        notes.isEmpty &&
        todos.isEmpty) {
      onProgress?.call(
        const AiProcessProgress(percent: 100, stageLabel: '분석할 기록이 없습니다'),
      );
      return const TimelineAiGenerationResult(
        createdCount: 0,
        skippedUserEditedCount: 0,
        linkedPaymentCount: 0,
        engineLabel: '기록 없음',
        usedFallback: true,
      );
    }

    onProgress?.call(
      const AiProcessProgress(percent: 20, stageLabel: 'AI 타임라인 초안 구성 중...'),
    );

    final rawHeuristicDrafts = _buildHeuristicDrafts(
      dayStart: dayStart,
      voiceSegs: voiceSegs,
      mobileSessions: mobileSessions,
      pcSessions: pcSessions,
      visits: visits,
      payments: payments,
      notes: notes,
      todos: todos,
    );
    final heuristicDrafts = rawHeuristicDrafts
        .where(
          (d) => !detectedSleepCandidates.any(
            (s) => s.overlaps(d.startLocal.toUtc(), d.endLocal.toUtc()),
          ),
        )
        .toList();

    final result = await _router.generateText(
      systemPrompt: systemPrompt,
      userPrompt:
          '날짜: $dateKey\n\n아래 6개 신호 기록을 30분~3시간 단위 매크로 타임라인 JSON으로 통합해 주세요.\n$sourceSummary',
      heuristicFallback: () => jsonEncode({
        'blocks': [
          for (final d in heuristicDrafts)
            {
              'title': d.title,
              'start': _hhmm(d.startLocal),
              'end': _hhmm(d.endLocal),
              'categoryId': d.categoryId,
              'note': d.note,
              'paymentIds': d.paymentIds,
            },
        ],
      }),
      temperature: 0.15,
      maxTokens: 1400,
      formatJson: true,
      onProgress: onProgress,
    );

    onProgress?.call(
      const AiProcessProgress(percent: 90, stageLabel: '타임라인 블록 반영 중...'),
    );

    final parsed = _parseDraftBlocks(
      rawText: result.text,
      dayStart: dayStart,
      fallback: heuristicDrafts,
    );

    // Replace any pre-existing aiDraft blocks on this date (including any
    // colliding with user-authored manual/userEdited/imported blocks).
    final now = _clock();
    final staleAiIds = store.activities
        .where(
          (a) =>
              !a.isDeleted &&
              a.sourceVersion == SourceVersion.aiDraft &&
              ((a.endUtc.toLocal().isAfter(dayStart) &&
                      a.startUtc.toLocal().isBefore(dayEnd)) ||
                  existingUserBlocks.any(
                    (u) =>
                        u.startUtc.isBefore(a.endUtc) &&
                        u.endUtc.isAfter(a.startUtc),
                  )),
        )
        .map((a) => a.id)
        .toList();
    for (final id in staleAiIds) {
      store.deleteActivity(id);
    }

    var createdCount = 0;
    var skippedCount = 0;
    var linkedPayments = 0;
    final paymentsById = {for (final p in payments) p.id: p};

    for (var i = 0; i < parsed.length; i++) {
      final d = parsed[i];
      final startUtc = d.startLocal.toUtc();
      final endUtc = d.endLocal.isAfter(d.startLocal)
          ? d.endLocal.toUtc()
          : d.startLocal.add(const Duration(minutes: 30)).toUtc();

      final overlapsUserEdited = existingUserBlocks.any(
        (u) => u.startUtc.isBefore(endUtc) && u.endUtc.isAfter(startUtc),
      );
      if (overlapsUserEdited) {
        skippedCount++;
        continue;
      }

      final blockId = 'act_ai_${dateKey}_${i}_${now.microsecondsSinceEpoch}';
      final created = store.upsertActivity(
        ActivityBlock(
          id: blockId,
          title: d.title,
          startUtc: startUtc,
          endUtc: endUtc,
          categoryId: _validCategoryIds.contains(d.categoryId)
              ? d.categoryId
              : 'cat_other',
          note: d.note,
          sourceVersion: SourceVersion.aiDraft,
          updatedAtUtc: now,
        ),
      );
      if (!created) {
        skippedCount++;
        continue;
      }
      createdCount++;

      // Link explicitly referenced paymentIds (without overriding dismissed/linked).
      for (final pid in d.paymentIds) {
        final p = paymentsById[pid];
        if (p != null && p.activityBlockId == null && !p.skipActivityLink) {
          store.upsertPayment(p.copyWith(activityBlockId: blockId));
          linkedPayments++;
        }
      }
      // Also auto-link unlinked payments whose timestamp falls inside [startUtc, endUtc].
      for (final p in payments) {
        final latest = store.payments.where((x) => x.id == p.id).firstOrNull;
        if (latest == null ||
            latest.isDeleted ||
            latest.activityBlockId != null ||
            latest.skipActivityLink) {
          continue;
        }
        if (!latest.timestampUtc.isBefore(startUtc) &&
            !latest.timestampUtc.isAfter(endUtc)) {
          store.upsertPayment(latest.copyWith(activityBlockId: blockId));
          linkedPayments++;
        }
      }
    }

    if (alsoGenerateDiary && _diaryGenerator != null) {
      onProgress?.call(
        const AiProcessProgress(percent: 94, stageLabel: '하루 일기 자동 갱신 중...'),
      );
      await _diaryGenerator.generateForDate(store: store, localDate: dayStart);
    }

    onProgress?.call(
      AiProcessProgress(
        percent: 100,
        stageLabel: 'AI 타임라인 작성 완료 ($createdCount건)',
      ),
    );

    return TimelineAiGenerationResult(
      createdCount: createdCount,
      skippedUserEditedCount: skippedCount,
      linkedPaymentCount: linkedPayments,
      engineLabel: result.engineLabel,
      usedFallback: result.usedFallback,
    );
  }

  String _buildSourceSummary({
    required String dateKey,
    required List<VoiceTranscriptSegment> voiceSegs,
    required List<DeviceActivitySession> mobileSessions,
    required List<DeviceActivitySession> pcSessions,
    required List<LocationVisit> visits,
    required List<PaymentLog> payments,
    required List<QuickNote> notes,
    required List<TodoSchedule> todos,
    required List<ActivityBlock> existingUserBlocks,
    List<SleepCandidate> detectedSleepCandidates = const [],
  }) {
    final buf = StringBuffer();
    if (existingUserBlocks.isNotEmpty) {
      buf.writeln('[사용자 확정 일과 — 겹치는 시간은 건너뛰세요]');
      for (final b in existingUserBlocks) {
        buf.writeln(
          '- ${_hhmm(b.startUtc.toLocal())}~${_hhmm(b.endUtc.toLocal())} ${b.title}',
        );
      }
    }
    if (detectedSleepCandidates.isNotEmpty) {
      buf.writeln('[감지된 수면 구간 — 주간 일과 배치 제외 참고용 (자동 저장 금지)]');
      for (final s in detectedSleepCandidates) {
        buf.writeln(
          '- ${_hhmm(s.startUtc.toLocal())}~${_hhmm(s.endUtc.toLocal())} (${s.source.label})',
        );
      }
    }
    if (voiceSegs.isNotEmpty) {
      buf.writeln('[1. 워치·휴대폰 음성 전사]');
      for (final s in voiceSegs) {
        buf.writeln(
          '- ${_hhmm(s.startedAtUtc.toLocal())}~${_hhmm(s.endedAtUtc.toLocal())}: ${s.text}',
        );
      }
    }
    if (mobileSessions.isNotEmpty) {
      buf.writeln('[2. 모바일 앱 사용·화면·미디어 기록]');
      for (final s in mobileSessions) {
        buf.writeln(_formatTelemetryLine(s));
      }
    }
    if (pcSessions.isNotEmpty) {
      buf.writeln('[3. PC 활성 프로그램·전원·자리비움 기록]');
      for (final s in pcSessions) {
        buf.writeln(_formatTelemetryLine(s));
      }
    }
    if (visits.isNotEmpty) {
      buf.writeln('[4. 위치 방문]');
      for (final v in visits) {
        final depart = v.departedAtUtc != null
            ? '~${_hhmm(v.departedAtUtc!.toLocal())}'
            : '';
        buf.writeln(
          '- ${_hhmm(v.arrivedAtUtc.toLocal())}$depart ${v.placeName}',
        );
      }
    }
    if (payments.isNotEmpty) {
      buf.writeln('[5. 결제 알림]');
      for (final p in payments) {
        buf.writeln(
          '- id=${p.id} ${_hhmm(p.timestampUtc.toLocal())} ${p.merchant} ${p.effectiveAmount}원',
        );
      }
    }
    if (notes.isNotEmpty || todos.isNotEmpty) {
      buf.writeln('[6. 빠른 메모·완료된 할 일]');
      for (final n in notes) {
        buf.writeln('- 메모 ${_hhmm(n.createdAtUtc.toLocal())} ${n.content}');
      }
      for (final t in todos) {
        buf.writeln('- 할일 ${_hhmm(t.dueAtUtc!.toLocal())} ${t.title}');
      }
    }
    return buf.toString().trim();
  }

  static String _formatTelemetryLine(DeviceActivitySession s) {
    final start = _hhmm(s.startedAtUtc.toLocal());
    if (s.kind == ActivitySessionKind.powerState) {
      return '- $start [전원] ${s.detailTitle ?? s.appLabel}';
    }
    final end = _hhmm(s.endedAtUtc.toLocal());
    final mins = (s.durationSeconds / 60).round();
    final kindLabel = switch (s.kind) {
      ActivitySessionKind.mediaPlayback => '미디어',
      ActivitySessionKind.afkIdle => '자리비움',
      ActivitySessionKind.browserHistory => '브라우저',
      _ => s.appLabel,
    };
    final detail = (s.detailTitle != null && s.detailTitle!.isNotEmpty)
        ? ' (${s.detailTitle})'
        : '';
    if (s.kind == ActivitySessionKind.afkIdle) {
      return '- $start~$end ($mins분) [자리비움]$detail';
    }
    return '- $start~$end ($mins분) [$kindLabel] ${s.appLabel}$detail';
  }

  List<_DraftBlock> _buildHeuristicDrafts({
    required DateTime dayStart,
    required List<VoiceTranscriptSegment> voiceSegs,
    required List<DeviceActivitySession> mobileSessions,
    required List<DeviceActivitySession> pcSessions,
    required List<LocationVisit> visits,
    required List<PaymentLog> payments,
    required List<QuickNote> notes,
    required List<TodoSchedule> todos,
  }) {
    final drafts = <_DraftBlock>[];

    // Cluster meaningful PC + mobile telemetry sessions into 30m–3h macro blocks.
    final clusteredTelemetry = _clusterTelemetrySessions([
      ...pcSessions,
      ...mobileSessions,
    ]);
    drafts.addAll(clusteredTelemetry);

    for (final v in visits) {
      final s = v.arrivedAtUtc.toLocal();
      final e =
          v.departedAtUtc?.toLocal() ?? s.add(const Duration(minutes: 45));
      drafts.add(
        _DraftBlock(
          title: v.placeName,
          startLocal: s,
          endLocal: e.isAfter(s) ? e : s.add(const Duration(minutes: 30)),
          categoryId: _guessCategory(v.placeName),
          note: '위치 방문 기반 AI 초안',
          paymentIds: const [],
        ),
      );
    }

    for (final seg in voiceSegs) {
      final s = seg.startedAtUtc.toLocal();
      final e = seg.endedAtUtc.toLocal();
      final end = e.isAfter(s.add(const Duration(minutes: 5)))
          ? e
          : s.add(const Duration(minutes: 30));
      final shortTitle = seg.text.length > 24
          ? '${seg.text.substring(0, 24)}...'
          : seg.text;
      drafts.add(
        _DraftBlock(
          title: shortTitle,
          startLocal: s,
          endLocal: end,
          categoryId: _guessCategory(seg.text),
          note: seg.text,
          paymentIds: const [],
        ),
      );
    }

    for (final n in notes) {
      final s = n.createdAtUtc.toLocal();
      drafts.add(
        _DraftBlock(
          title: n.content.length > 24
              ? '${n.content.substring(0, 24)}...'
              : n.content,
          startLocal: s,
          endLocal: s.add(const Duration(minutes: 30)),
          categoryId: _guessCategory(n.content),
          note: n.content,
          paymentIds: const [],
        ),
      );
    }

    for (final t in todos) {
      final s = t.dueAtUtc!.toLocal();
      drafts.add(
        _DraftBlock(
          title: t.title,
          startLocal: s,
          endLocal: s.add(const Duration(minutes: 30)),
          categoryId: t.categoryId ?? _guessCategory(t.title),
          note: '완료된 할 일 기반 AI 초안',
          paymentIds: const [],
        ),
      );
    }

    for (final p in payments) {
      final s = p.timestampUtc.toLocal();
      final covered = drafts.any(
        (d) => !s.isBefore(d.startLocal) && !s.isAfter(d.endLocal),
      );
      if (covered) continue;
      drafts.add(
        _DraftBlock(
          title: p.merchant,
          startLocal: s,
          endLocal: s.add(const Duration(minutes: 30)),
          categoryId: _guessCategory(p.merchant),
          note: '${p.effectiveAmount}원 결제 알림 기반 AI 초안',
          paymentIds: [p.id],
        ),
      );
    }

    drafts.sort((a, b) => a.startLocal.compareTo(b.startLocal));
    return drafts;
  }

  List<_DraftBlock> _clusterTelemetrySessions(
    List<DeviceActivitySession> sessions,
  ) {
    final active =
        sessions
            .where(
              (s) =>
                  s.kind != ActivitySessionKind.powerState &&
                  s.kind != ActivitySessionKind.afkIdle &&
                  s.durationSeconds >= 60,
            )
            .toList()
          ..sort((a, b) => a.startedAtUtc.compareTo(b.startedAtUtc));
    if (active.isEmpty) return const [];

    final clusters = <_TelemetryCluster>[];
    for (final s in active) {
      final category = _categoryForTelemetry(s);
      if (clusters.isNotEmpty) {
        final prev = clusters.last;
        final gap = s.startedAtUtc.difference(prev.endUtc);
        final spanIfMerged = s.endedAtUtc.difference(prev.startUtc);
        if (prev.categoryId == category &&
            gap <= const Duration(minutes: 15) &&
            spanIfMerged <= const Duration(hours: 3)) {
          prev.add(s);
          continue;
        }
      }
      clusters.add(_TelemetryCluster(categoryId: category, first: s));
    }

    final out = <_DraftBlock>[];
    for (final c in clusters) {
      if (c.totalSeconds < 5 * 60) continue;
      final startLocal = c.startUtc.toLocal();
      var endLocal = c.endUtc.toLocal();
      if (endLocal.difference(startLocal) < const Duration(minutes: 15)) {
        endLocal = startLocal.add(const Duration(minutes: 15));
      }
      out.add(
        _DraftBlock(
          title: c.buildTitle(),
          startLocal: startLocal,
          endLocal: endLocal,
          categoryId: c.categoryId,
          note: c.buildNote(),
          paymentIds: const [],
        ),
      );
    }
    return out;
  }

  static String _categoryForTelemetry(DeviceActivitySession s) {
    final hay = '${s.appId} ${s.appLabel} ${s.detailTitle ?? ''}'.toLowerCase();
    if (hay.contains('code.exe') ||
        hay.contains('cursor.exe') ||
        hay.contains('devenv') ||
        hay.contains('idea64') ||
        hay.contains('terminal') ||
        hay.contains('powershell') ||
        hay.contains('cmd.exe') ||
        hay.contains('slack') ||
        hay.contains('notion') ||
        hay.contains('flutter') ||
        hay.contains('개발')) {
      return 'cat_work';
    }
    if (hay.contains('league of legends') ||
        hay.contains('valorant') ||
        hay.contains('steam') ||
        hay.contains('youtube') ||
        hay.contains('netflix') ||
        hay.contains('spotify') ||
        hay.contains('melon') ||
        hay.contains('discord') ||
        s.kind == ActivitySessionKind.mediaPlayback) {
      return 'cat_culture';
    }
    if (hay.contains('obsidian') ||
        hay.contains('docs') ||
        hay.contains('강의') ||
        hay.contains('공부') ||
        hay.contains('논문')) {
      return 'cat_study';
    }
    return _guessCategory(hay);
  }

  List<_DraftBlock> _parseDraftBlocks({
    required String rawText,
    required DateTime dayStart,
    required List<_DraftBlock> fallback,
  }) {
    final cleaned = rawText
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .trim();
    try {
      final decoded = jsonDecode(cleaned);
      final List<Object?>? items;
      if (decoded is List) {
        items = decoded;
      } else if (decoded is Map<String, Object?>) {
        final candidate =
            decoded['blocks'] ??
            decoded['activities'] ??
            decoded['timeline'] ??
            decoded['items'] ??
            decoded.values.whereType<List<Object?>>().firstOrNull;
        items = candidate is List ? candidate : null;
      } else {
        items = null;
      }
      if (items == null) return fallback;
      final out = <_DraftBlock>[];
      for (final raw in items.whereType<Map<String, Object?>>()) {
        final title = (raw['title'] as String? ?? '').trim();
        final startStr = (raw['start'] as String? ?? '').trim();
        final endStr = (raw['end'] as String? ?? '').trim();
        final start = _parseTimeOnDay(dayStart, startStr);
        if (title.isEmpty || start == null) continue;
        final parsedEnd = _parseTimeOnDay(dayStart, endStr);
        final end = (parsedEnd != null && parsedEnd.isAfter(start))
            ? parsedEnd
            : start.add(const Duration(minutes: 30));
        final cat = raw['categoryId'] as String? ?? _guessCategory(title);
        final note = (raw['note'] as String? ?? '').trim();
        final paymentIds = (raw['paymentIds'] is List)
            ? (raw['paymentIds'] as List).whereType<String>().toList()
            : const <String>[];
        out.add(
          _DraftBlock(
            title: title,
            startLocal: start,
            endLocal: end,
            categoryId: _validCategoryIds.contains(cat)
                ? cat
                : _guessCategory(title),
            note: note,
            paymentIds: paymentIds,
          ),
        );
      }
      return out.isNotEmpty ? out : fallback;
    } on FormatException {
      return fallback;
    }
  }

  static DateTime? _parseTimeOnDay(DateTime dayStart, String hhmm) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm);
    if (m == null) return null;
    final h = int.tryParse(m.group(1)!);
    final min = int.tryParse(m.group(2)!);
    if (h == null || min == null || h < 0 || h > 23 || min < 0 || min > 59) {
      return null;
    }
    return DateTime(dayStart.year, dayStart.month, dayStart.day, h, min);
  }

  static String _guessCategory(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('카페') ||
        lower.contains('커피') ||
        lower.contains('스타벅스') ||
        lower.contains('투썸')) {
      return 'cat_cafe';
    }
    if (lower.contains('점심') ||
        lower.contains('저녁') ||
        lower.contains('식사') ||
        lower.contains('밥') ||
        lower.contains('식당')) {
      return 'cat_food';
    }
    if (lower.contains('지하철') ||
        lower.contains('버스') ||
        lower.contains('택시') ||
        lower.contains('이동')) {
      return 'cat_transport';
    }
    if (lower.contains('운동') ||
        lower.contains('헬스') ||
        lower.contains('러닝') ||
        lower.contains('수영')) {
      return 'cat_exercise';
    }
    if (lower.contains('공부') ||
        lower.contains('강의') ||
        lower.contains('수업') ||
        lower.contains('독서')) {
      return 'cat_study';
    }
    if (lower.contains('회의') ||
        lower.contains('개발') ||
        lower.contains('업무') ||
        lower.contains('작업') ||
        lower.contains('미팅')) {
      return 'cat_work';
    }
    return 'cat_other';
  }

  static String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

class _TelemetryCluster {
  _TelemetryCluster({
    required this.categoryId,
    required DeviceActivitySession first,
  }) : startUtc = first.startedAtUtc,
       endUtc = first.endedAtUtc {
    add(first);
  }

  final String categoryId;
  DateTime startUtc;
  DateTime endUtc;
  int totalSeconds = 0;
  final Map<String, int> _appDurations = {};

  void add(DeviceActivitySession s) {
    if (s.startedAtUtc.isBefore(startUtc)) startUtc = s.startedAtUtc;
    if (s.endedAtUtc.isAfter(endUtc)) endUtc = s.endedAtUtc;
    totalSeconds += s.durationSeconds;
    _appDurations[s.appLabel] =
        (_appDurations[s.appLabel] ?? 0) + s.durationSeconds;
  }

  String buildTitle() {
    if (categoryId == 'cat_work') return 'PC 개발·작업';
    if (categoryId == 'cat_study') return '학습·자료 정리';
    if (categoryId == 'cat_culture') {
      final top = _topApp();
      return top.isEmpty ? '여가·미디어' : '$top · 여가';
    }
    return _topApp().isEmpty ? '기기 활동' : _topApp();
  }

  String buildNote() {
    final apps = _appDurations.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final names = apps.take(3).map((e) => e.key).join(', ');
    return '기기 활동 기반 자동 묶음: $names';
  }

  String _topApp() {
    if (_appDurations.isEmpty) return '';
    final apps = _appDurations.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return apps.first.key;
  }
}

class _DraftBlock {
  const _DraftBlock({
    required this.title,
    required this.startLocal,
    required this.endLocal,
    required this.categoryId,
    required this.note,
    required this.paymentIds,
  });

  final String title;
  final DateTime startLocal;
  final DateTime endLocal;
  final String categoryId;
  final String note;
  final List<String> paymentIds;
}

final timelineAiGeneratorProvider = Provider<TimelineAiGenerator>(
  (ref) => TimelineAiGenerator(
    router: ref.watch(llmRouterProvider),
    diaryGenerator: ref.watch(diaryGeneratorProvider),
    pcCollectorBridge: ref.watch(pcCollectorBridgeProvider),
    browserHistoryReader: ref.watch(pcBrowserHistoryReaderProvider),
  ),
);
