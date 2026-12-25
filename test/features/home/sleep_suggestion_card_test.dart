import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/home/presentation/sleep_suggestion_card.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

void main() {
  testWidgets(
    'SleepSuggestionCard supports confirm with 1s Undo and dismiss with 1s Undo',
    (tester) async {
      final now = DateTime.utc(2026, 12, 25, 0, 0);
      final store = TdayStore(clock: () => now, seed: false);
      final cand = SleepCandidate(
        id: 'sleep_hc_ui',
        startUtc: DateTime(2026, 12, 24, 23, 30).toUtc(),
        endUtc: DateTime(2026, 12, 25, 7, 15).toUtc(),
        source: SleepSource.healthConnect,
        confidence: 0.95,
        stagesSummary: '깊은 수면 1h 20m · REM 1h 10m',
      );
      store.ingestSleepCandidates([cand]);

      await tester.pumpTday(
        store: store,
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SleepSuggestionCard(
              selectedDayStart: DateTime(2026, 12, 25),
              clock: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Health Connect'), findsOneWidget);
      expect(find.text('깊은 수면 1h 20m · REM 1h 10m'), findsOneWidget);
      expect(find.text('수면 기록으로 추가'), findsOneWidget);
      expect(find.text('수정 후 추가'), findsOneWidget);
      expect(find.text('무시'), findsOneWidget);

      // Confirm + Undo
      await tester.tap(find.text('수면 기록으로 추가'));
      await tester.pumpAndSettle();
      expect(store.activities.any((a) => a.categoryId == 'cat_sleep'), isTrue);
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).duration,
        const Duration(seconds: 1),
      );
      await tester.tap(find.text('되돌리기'));
      await tester.pumpAndSettle();
      expect(store.activities.any((a) => a.categoryId == 'cat_sleep'), isFalse);
      expect(store.pendingSleepCandidates, hasLength(1));

      // Dismiss + Undo
      await tester.tap(find.text('무시'));
      await tester.pumpAndSettle();
      expect(store.dismissedSleepCandidateIds, contains('sleep_hc_ui'));
      await tester.tap(find.text('되돌리기'));
      await tester.pumpAndSettle();
      expect(store.dismissedSleepCandidateIds, isEmpty);
      expect(store.pendingSleepCandidates, hasLength(1));
    },
  );
}
