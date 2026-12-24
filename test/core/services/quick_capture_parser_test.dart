import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/services/quick_capture_parser.dart';

void main() {
  group('QuickCaptureParser', () {
    test('splits multi-slot Korean natural language with AM/PM and next-day midnight inference', () {
      const input =
          '00시부터 6시까지 게임하면서 놀고 그다음에 6시부터 오후 2시까지는 그 개인 개발 작업한 다음에 또 2시부터 오후 9시까지는 잠을 잤어. 그리고 다시 오후 9시부터 익일 00시까지 개발 작업 및 게임을 했어';
      final targetDate = DateTime(2026, 12, 24);
      final result = QuickCaptureParser.parse(input, targetDate: targetDate);

      expect(result.slots.length, 4);

      final s0 = result.slots[0];
      expect(s0.startLocal, DateTime(2026, 12, 24, 0, 0));
      expect(s0.endLocal, DateTime(2026, 12, 24, 6, 0));
      expect(s0.crossesMidnight, isFalse);
      expect(s0.categoryKey, 'leisure');

      final s1 = result.slots[1];
      expect(s1.startLocal, DateTime(2026, 12, 24, 6, 0));
      expect(s1.endLocal, DateTime(2026, 12, 24, 14, 0));
      expect(s1.crossesMidnight, isFalse);
      expect(s1.categoryKey, 'work');

      final s2 = result.slots[2];
      expect(s2.startLocal, DateTime(2026, 12, 24, 14, 0));
      expect(s2.endLocal, DateTime(2026, 12, 24, 21, 0));
      expect(s2.crossesMidnight, isFalse);
      expect(s2.categoryKey, 'bedtime');

      final s3 = result.slots[3];
      expect(s3.startLocal, DateTime(2026, 12, 24, 21, 0));
      expect(s3.endLocal, DateTime(2026, 12, 25, 0, 0));
      expect(s3.crossesMidnight, isTrue);
      expect(s3.categoryKey, 'work');
    });

    test(
      'extracts per-slot amounts and commits ActivityBlocks to targetDate',
      () {
        final store = TdayStore(seed: false);
        final targetDate = DateTime(2026, 12, 20);
        final count = QuickCaptureParser.commitToStore(
          store,
          rawText: '12시부터 오후 1시까지 점심 식사 9,500원, 오후 1시부터 2시까지 카페 4,500원',
          targetDate: targetDate,
        );

        expect(count, 2);
        expect(store.activities.length, 2);
        expect(store.activities.first.startUtc.toLocal().day, 20);
        expect(store.payments.length, 2);
        expect(store.payments.map((p) => p.amount), containsAll([9500, 4500]));
      },
    );

    test('falls back to QuickNote when no time range is present', () {
      final store = TdayStore(seed: false);
      final count = QuickCaptureParser.commitToStore(
        store,
        rawText: '내일 카페 4,500원',
        targetDate: DateTime(2026, 12, 24),
      );
      expect(count, 1);
      expect(store.activities, isEmpty);
      expect(store.quickNotes.length, 1);
      expect(store.quickNotes.first.amount, 4500);
    });
  });
}
