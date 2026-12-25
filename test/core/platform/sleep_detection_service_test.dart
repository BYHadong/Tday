import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/sleep_detection_service.dart';

void main() {
  SleepCandidate makeCandidate({
    required String id,
    required DateTime startUtc,
    required DateTime endUtc,
    required SleepSource source,
    double confidence = 0.8,
    String? stagesSummary,
  }) => SleepCandidate(
    id: id,
    startUtc: startUtc,
    endUtc: endUtc,
    source: source,
    confidence: confidence,
    stagesSummary: stagesSummary,
  );

  test(
    'resolveBestSleepCandidates enforces Tier 1 > Tier 2 > Tier 3 priority',
    () {
      final s = DateTime.utc(2026, 12, 24, 14, 30);
      final e = DateTime.utc(2026, 12, 24, 22, 15);
      final hc = makeCandidate(
        id: 'hc_1',
        startUtc: s,
        endUtc: e,
        source: SleepSource.healthConnect,
        confidence: 0.95,
        stagesSummary: '깊은 수면 1h 20m',
      );
      final api = makeCandidate(
        id: 'api_1',
        startUtc: s.add(const Duration(minutes: 10)),
        endUtc: e.subtract(const Duration(minutes: 5)),
        source: SleepSource.sleepApi,
        confidence: 0.75,
      );
      final heur = makeCandidate(
        id: 'heur_1',
        startUtc: s.subtract(const Duration(minutes: 15)),
        endUtc: e.add(const Duration(minutes: 15)),
        source: SleepSource.heuristic,
        confidence: 0.50,
      );

      final tier1Wins = resolveBestSleepCandidates(
        rawCandidates: [heur, api, hc],
        existingActivities: const [],
      );
      expect(tier1Wins, hasLength(1));
      expect(tier1Wins.single.id, 'hc_1');

      final tier2Wins = resolveBestSleepCandidates(
        rawCandidates: [heur, api],
        existingActivities: const [],
      );
      expect(tier2Wins, hasLength(1));
      expect(tier2Wins.single.id, 'api_1');

      final tier3Wins = resolveBestSleepCandidates(
        rawCandidates: [heur],
        existingActivities: const [],
      );
      expect(tier3Wins, hasLength(1));
      expect(tier3Wins.single.id, 'heur_1');

      final tier3Disabled = resolveBestSleepCandidates(
        rawCandidates: [heur],
        existingActivities: const [],
        heuristicFallbackEnabled: false,
      );
      expect(tier3Disabled, isEmpty);
    },
  );

  test('resolveBestSleepCandidates suppresses dismissed IDs and existing cat_sleep overlap', () {
    final s = DateTime.utc(2026, 12, 24, 14, 30);
    final e = DateTime.utc(2026, 12, 24, 22, 15);
    final hc = makeCandidate(
      id: 'hc_dup',
      startUtc: s,
      endUtc: e,
      source: SleepSource.healthConnect,
      confidence: 0.95,
    );
    final dismissed = resolveBestSleepCandidates(
      rawCandidates: [hc, hc],
      existingActivities: const [],
      dismissedIds: const {'hc_dup'},
    );
    expect(dismissed, isEmpty);

    final covered = resolveBestSleepCandidates(
      rawCandidates: [hc],
      existingActivities: [
        ActivityBlock(
          id: 'sleep_existing',
          title: '수면',
          startUtc: s.add(const Duration(hours: 1)),
          endUtc: e.subtract(const Duration(hours: 1)),
          categoryId: 'cat_sleep',
          sourceVersion: SourceVersion.userEdited,
          updatedAtUtc: e,
        ),
      ],
    );
    expect(covered, isEmpty);
  });

  test('confirmSleepCandidate creates userEdited midnight-crossing cat_sleep block and persists dismissed IDs', () {
    final now = DateTime.utc(2026, 12, 25, 0, 0);
    final store = TdayStore(clock: () => now, seed: false);
    final start = DateTime(2026, 12, 24, 23, 30).toUtc();
    final end = DateTime(2026, 12, 25, 7, 15).toUtc();
    final cand = makeCandidate(
      id: 'sleep_hc_night',
      startUtc: start,
      endUtc: end,
      source: SleepSource.healthConnect,
      confidence: 0.95,
      stagesSummary: '깊은 수면 1h 20m · REM 1h 10m',
    );
    store.ingestSleepCandidates([cand]);
    expect(store.sleepCandidatesForDate(DateTime(2026, 12, 25)), hasLength(1));

    final created = store.confirmSleepCandidate(cand);
    expect(created.categoryId, 'cat_sleep');
    expect(created.sourceVersion, SourceVersion.userEdited);
    expect(created.crossesLocalMidnight, isTrue);
    expect(created.note, '깊은 수면 1h 20m · REM 1h 10m');
    expect(store.pendingSleepCandidates, isEmpty);

    final cand2 = makeCandidate(
      id: 'sleep_api_dismiss',
      startUtc: DateTime(2026, 12, 25, 23, 0).toUtc(),
      endUtc: DateTime(2026, 12, 26, 6, 30).toUtc(),
      source: SleepSource.sleepApi,
      confidence: 0.75,
    );
    store.ingestSleepCandidates([cand2]);
    store.dismissSleepCandidate(cand2.id);

    final reloaded = TdayStore(clock: () => now, seed: false);
    reloaded.loadFromJson(store.toJson());
    expect(reloaded.dismissedSleepCandidateIds, contains('sleep_api_dismiss'));
    reloaded.ingestSleepCandidates([cand2]);
    expect(reloaded.pendingSleepCandidates, isEmpty);
  });
}
