import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/utils/timeline_slot_resolver.dart';

void main() {
  group('resolveNextTimelineSlot', () {
    test('uses latest block end time + 1h when day already has blocks', () {
      final day = DateTime(2026, 12, 24);
      final blocks = [
        ActivityBlock(
          id: 'b1',
          title: '오전 업무',
          startUtc: DateTime(2026, 12, 24, 9, 0).toUtc(),
          endUtc: DateTime(2026, 12, 24, 11, 30).toUtc(),
          categoryId: 'cat_work',
          updatedAtUtc: DateTime.utc(2026, 12, 24),
        ),
        ActivityBlock(
          id: 'b2',
          title: '점심 식사',
          startUtc: DateTime(2026, 12, 24, 12, 0).toUtc(),
          endUtc: DateTime(2026, 12, 24, 13, 15).toUtc(),
          categoryId: 'cat_food',
          updatedAtUtc: DateTime.utc(2026, 12, 24),
        ),
      ];

      final slot = resolveNextTimelineSlot(
        dayBlocks: blocks,
        selectedDayStart: day,
        nowLocal: DateTime(2026, 12, 24, 16, 10),
      );

      expect(slot.startLocal, DateTime(2026, 12, 24, 13, 15));
      expect(slot.endLocal, DateTime(2026, 12, 24, 14, 15));
      expect(slot.crossesMidnight, isFalse);
    });

    test(
      'clamps endLocal to next-day 00:00 when latest block ends at 23:30',
      () {
        final day = DateTime(2026, 12, 24);
        final blocks = [
          ActivityBlock(
            id: 'b_late',
            title: '야간 작업',
            startUtc: DateTime(2026, 12, 24, 22, 0).toUtc(),
            endUtc: DateTime(2026, 12, 24, 23, 30).toUtc(),
            categoryId: 'cat_work',
            updatedAtUtc: DateTime.utc(2026, 12, 24),
          ),
        ];

        final slot = resolveNextTimelineSlot(
          dayBlocks: blocks,
          selectedDayStart: day,
          nowLocal: DateTime(2026, 12, 24, 23, 35),
        );

        expect(slot.startLocal, DateTime(2026, 12, 24, 23, 30));
        expect(slot.endLocal, DateTime(2026, 12, 25, 0, 0));
        expect(slot.crossesMidnight, isTrue);
      },
    );

    test('floors current time to 15 minutes when today is empty', () {
      final today = DateTime(2026, 12, 24);
      final slot = resolveNextTimelineSlot(
        dayBlocks: const [],
        selectedDayStart: today,
        nowLocal: DateTime(2026, 12, 24, 14, 37),
      );

      expect(slot.startLocal, DateTime(2026, 12, 24, 14, 30));
      expect(slot.endLocal, DateTime(2026, 12, 24, 15, 30));
      expect(slot.crossesMidnight, isFalse);
    });

    test('defaults to 09:00 ~ 10:00 when non-today date is empty', () {
      final otherDay = DateTime(2026, 12, 20);
      final slot = resolveNextTimelineSlot(
        dayBlocks: const [],
        selectedDayStart: otherDay,
        nowLocal: DateTime(2026, 12, 24, 14, 37),
      );

      expect(slot.startLocal, DateTime(2026, 12, 20, 9, 0));
      expect(slot.endLocal, DateTime(2026, 12, 20, 10, 0));
      expect(slot.crossesMidnight, isFalse);
    });
  });
}
