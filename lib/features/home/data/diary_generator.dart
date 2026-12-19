import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/llm_router.dart';

/// Builds a structured Korean prompt for a calendar date and generates a
/// [DailyDiary] via [LlmRouter].
class DiaryGenerator {
  DiaryGenerator({required LlmRouter router})
    : _router = router; // ignore: prefer_initializing_formals

  final LlmRouter _router;

  static const String systemPrompt =
      '당신은 사용자의 하루 기록을 바탕으로 자연스러운 한국어 일기를 작성하는 도우미입니다.\n'
      '- 반드시 1인칭("나는", "오늘") 시점으로 작성하세요.\n'
      '- 제공된 활동, 지출, 일정/할 일, 메모, 방문 장소 외의 사실은 절대 지어내지 마세요.\n'
      '- 지출 내역이나 시간 사용의 핵심 포인트를 자연스럽게 녹여 쓰세요.\n'
      '- 3~6개의 짧은 문단으로 구성하세요.';

  /// Formats `yyyy-MM-dd` from a local [DateTime].
  static String dateKeyOf(DateTime localDate) {
    final y = localDate.year.toString().padLeft(4, '0');
    final m = localDate.month.toString().padLeft(2, '0');
    final d = localDate.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Generates and persists a [DailyDiary] for [localDate].
  Future<DailyDiary> generateForDate({
    required TdayStore store,
    required DateTime localDate,
  }) async {
    final dateKey = dateKeyOf(localDate);
    final summary = buildDaySummary(store: store, localDate: localDate);

    final result = await _router.generateText(
      systemPrompt: systemPrompt,
      userPrompt:
          '날짜: $dateKey\n\n오늘의 기록:\n$summary\n\n위 기록을 바탕으로 오늘의 일기를 작성해 주세요.',
      heuristicFallback: () => _heuristicDiary(dateKey, summary),
      temperature: 0.4,
      maxTokens: 1024,
    );

    final diary = DailyDiary(
      dateKey: dateKey,
      text: result.text,
      engine: result.engineLabel,
      model: result.model,
      createdAtUtc: DateTime.now().toUtc(),
      isUserEdited: false,
    );
    store.saveDailyDiary(diary);
    return diary;
  }

  /// Builds a structured text summary of all records on [localDate].
  String buildDaySummary({
    required TdayStore store,
    required DateTime localDate,
  }) {
    final startLocal = DateTime(localDate.year, localDate.month, localDate.day);
    final endLocal = startLocal.add(const Duration(days: 1));
    bool inDay(DateTime utc) {
      final local = utc.toLocal();
      return !local.isBefore(startLocal) && local.isBefore(endLocal);
    }

    final activities = store.activities
        .where((a) => inDay(a.startUtc))
        .toList();
    final payments = store.payments
        .where((p) => !p.isCancelled && inDay(p.timestampUtc))
        .toList();
    final todos = store.todos
        .where((t) => t.dueAtUtc != null && inDay(t.dueAtUtc!))
        .toList();
    final notes = store.quickNotes.where((n) => inDay(n.createdAtUtc)).toList();
    final visits = store.locationVisits
        .where((v) => inDay(v.arrivedAtUtc))
        .toList();

    final buf = StringBuffer();
    if (activities.isNotEmpty) {
      buf.writeln('[활동]');
      for (final a in activities) {
        final mins = a.endUtc.difference(a.startUtc).inMinutes;
        buf.writeln('- ${a.title} ($mins분)');
      }
    }
    if (payments.isNotEmpty) {
      final total = payments.fold<int>(0, (s, p) => s + p.amount);
      buf.writeln('[지출 총 $total원]');
      for (final p in payments) {
        buf.writeln('- ${p.merchant}: ${p.amount}원');
      }
    }
    if (todos.isNotEmpty) {
      buf.writeln('[일정/할 일]');
      for (final t in todos) {
        final mark = t.isCompleted ? '완료' : '미완료';
        buf.writeln('- ${t.title} ($mark)');
      }
    }
    if (notes.isNotEmpty) {
      buf.writeln('[메모]');
      for (final n in notes) {
        buf.writeln('- ${n.content}');
      }
    }
    if (visits.isNotEmpty) {
      buf.writeln('[방문 장소]');
      for (final v in visits) {
        buf.writeln('- ${v.placeName}');
      }
    }
    if (buf.isEmpty) {
      return '기록된 활동, 지출, 메모가 없습니다.';
    }
    return buf.toString().trim();
  }

  String _heuristicDiary(String dateKey, String summary) {
    if (summary == '기록된 활동, 지출, 메모가 없습니다.') {
      return '$dateKey 오늘은 아직 기록된 활동이나 지출이 없다.\n\n'
          '하루를 돌아보며 작은 메모나 일정을 남겨두면 더 풍성한 일기를 만들 수 있다.';
    }
    return '$dateKey 오늘의 기록을 정리해 보았다.\n\n$summary\n\n'
        '오늘 하루도 차근차근 기록을 남기며 마무리했다.';
  }
}

final diaryGeneratorProvider = Provider<DiaryGenerator>(
  (ref) => DiaryGenerator(router: ref.watch(llmRouterProvider)),
);
