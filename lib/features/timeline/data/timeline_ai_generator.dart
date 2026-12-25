import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/llm_router.dart';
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

/// Automatically drafts chronological [ActivityBlock] timeline entries from
/// voice transcripts, location visits, payment notifications, quick notes, and
/// completed todos using [LlmRouter] (with deterministic heuristic fallback).
///
/// Existing [SourceVersion.userEdited] blocks are always preserved untouched.
class TimelineAiGenerator {
  TimelineAiGenerator({
    required LlmRouter router,
    DiaryGenerator? diaryGenerator,
    DateTime Function()? clock,
  }) : _router = router, // ignore: prefer_initializing_formals
       _diaryGenerator = diaryGenerator, // ignore: prefer_initializing_formals
       _clock = clock ?? (() => DateTime.now().toUtc());

  final LlmRouter _router;
  final DiaryGenerator? _diaryGenerator;
  final DateTime Function() _clock;

  static const String systemPrompt =
      '당신은 사용자의 하루 기록을 시간순 타임라인 일과 블록 JSON으로 정리하는 도우미입니다.\n'
      '반드시 아래 스키마의 JSON 객체만 출력하세요 (마크다운/코드펜스/설명 금지):\n'
      '{"blocks":[{"title":"...","start":"HH:mm","end":"HH:mm","categoryId":"cat_work","note":"...","paymentIds":["..."]}]}\n'
      '허용 categoryId: cat_work, cat_study, cat_exercise, cat_sleep, cat_transport, cat_food, cat_cafe, cat_culture, cat_health, cat_other.\n'
      '제공된 기록(음성 전사, 방문 장소, 결제 알림, 메모, 할 일) 외의 사실은 지어내지 마세요.\n'
      '민감한 개인식별정보(카드번호, 계좌번호, 전화번호 등)는 출력에 포함하지 마세요.\n'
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
      const AiProcessProgress(percent: 10, stageLabel: '음성·위치·결제 기록 수집 중...'),
    );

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
      visits: visits,
      payments: payments,
      notes: notes,
      todos: todos,
      existingUserBlocks: existingUserBlocks,
      detectedSleepCandidates: detectedSleepCandidates,
    );

    if (voiceSegs.isEmpty &&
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
          '날짜: $dateKey\n\n아래 기록을 시간순 타임라인 JSON 배열로 정리해 주세요.\n$sourceSummary',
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
      maxTokens: 1200,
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
      buf.writeln('[음성 전사]');
      for (final s in voiceSegs) {
        buf.writeln(
          '- ${_hhmm(s.startedAtUtc.toLocal())}~${_hhmm(s.endedAtUtc.toLocal())}: ${s.text}',
        );
      }
    }
    if (visits.isNotEmpty) {
      buf.writeln('[위치 방문]');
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
      buf.writeln('[결제 알림]');
      for (final p in payments) {
        buf.writeln(
          '- id=${p.id} ${_hhmm(p.timestampUtc.toLocal())} ${p.merchant} ${p.effectiveAmount}원',
        );
      }
    }
    if (notes.isNotEmpty) {
      buf.writeln('[빠른 메모]');
      for (final n in notes) {
        buf.writeln('- ${_hhmm(n.createdAtUtc.toLocal())} ${n.content}');
      }
    }
    if (todos.isNotEmpty) {
      buf.writeln('[완료된 할 일]');
      for (final t in todos) {
        buf.writeln('- ${_hhmm(t.dueAtUtc!.toLocal())} ${t.title}');
      }
    }
    return buf.toString().trim();
  }

  List<_DraftBlock> _buildHeuristicDrafts({
    required DateTime dayStart,
    required List<VoiceTranscriptSegment> voiceSegs,
    required List<LocationVisit> visits,
    required List<PaymentLog> payments,
    required List<QuickNote> notes,
    required List<TodoSchedule> todos,
  }) {
    final drafts = <_DraftBlock>[];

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
  ),
);
