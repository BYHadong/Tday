import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 12, 11, 12, 0);

  test('USER_EDITED activity is not overwritten by AI_DRAFT', () {
    final store = TdayStore(clock: () => fixedNow, seed: false);
    final userBlock = ActivityBlock(
      id: 'a1',
      title: '사용자가 수정한 제목',
      startUtc: fixedNow,
      endUtc: fixedNow.add(const Duration(hours: 1)),
      categoryId: 'cat_work',
      sourceVersion: SourceVersion.userEdited,
      updatedAtUtc: fixedNow,
    );
    expect(store.upsertActivity(userBlock), isTrue);

    final aiBlock = userBlock.copyWith(
      title: 'AI가 덮어쓰려는 제목',
      sourceVersion: SourceVersion.aiDraft,
    );
    expect(store.upsertActivity(aiBlock), isFalse);
    expect(store.activities.first.title, '사용자가 수정한 제목');
  });

  test('cancelled payment is subtracted from effectiveAmount', () {
    final cancelled = PaymentLog(
      id: 'p1',
      timestampUtc: fixedNow,
      amount: 10000,
      merchant: '테스트',
      categoryId: 'cat_food',
      isCancelled: true,
    );
    expect(cancelled.effectiveAmount, 0);
  });

  test('duplicate payment detection and merge tombstones duplicates', () {
    final store = TdayStore(clock: () => fixedNow, seed: false);
    final p1 = PaymentLog(
      id: 'p1',
      timestampUtc: fixedNow,
      amount: 4800,
      merchant: '스타벅스',
      categoryId: 'cat_cafe',
    );
    final p2 = p1.copyWith(id: 'p2');
    store.upsertPayment(p1);
    store.upsertPayment(p2);

    final dupGroups = store.findDuplicatePayments();
    expect(dupGroups.length, 1);
    expect(dupGroups.first.length, 2);

    store.mergeDuplicatePayments('p1', ['p2']);
    expect(store.payments.length, 1);
    expect(store.payments.first.id, 'p1');
  });

  test('deleteActivity records ChangeLog and revertChangeLog restores it', () {
    final store = TdayStore(clock: () => fixedNow, seed: true);
    final firstId = store.activities.first.id;
    final initialCount = store.activities.length;

    store.deleteActivity(firstId);
    expect(store.activities.length, initialCount - 1);
    expect(store.changeLogs, isNotEmpty);

    final reverted = store.revertChangeLog(store.changeLogs.first.id);
    expect(reverted, isTrue);
    expect(store.activities.length, initialCount);
  });

  test('PaymentLog effectiveAmount handles partial refund and dutch pay', () {
    final p = PaymentLog(
      id: 'p_dutch',
      timestampUtc: fixedNow,
      amount: 30000,
      originalTotalAmount: 30000,
      myShareAmount: 15000,
      refundedAmount: 3000,
      merchant: '더치페이',
      categoryId: 'cat_food',
    );
    expect(p.effectiveAmount, 12000);

    final overRefunded = p.copyWith(refundedAmount: 50000);
    expect(overRefunded.effectiveAmount, 0);
  });

  test('TdayStore toJson/loadFromJson round-trips and wipeAllData clears', () {
    final store = TdayStore(clock: () => fixedNow, seed: true);
    final json = store.toJson();

    final restored = TdayStore(clock: () => fixedNow, seed: false);
    restored.loadFromJson(json);
    expect(restored.activities.length, store.activities.length);
    expect(restored.payments.length, store.payments.length);

    restored.wipeAllData();
    expect(restored.activities, isEmpty);
    expect(restored.payments, isEmpty);
    expect(restored.appSettings.isVaultInitialized, isTrue);
    expect(restored.appSettings.hasCompletedOnboarding, isTrue);
  });

  test(
    'applyRoutineTemplate inserts all blocks and habitStreakDays tracks',
    () {
      final store = TdayStore(clock: () => fixedNow, seed: true);
      final before = store.activities.length;
      final created = store.applyRoutineTemplate(
        'rt_weekend',
        fixedNow.toLocal(),
      );
      expect(created.length, 2);
      expect(store.activities.length, before + 2);

      store.toggleHabitForDate('todo_1', fixedNow.toLocal());
      expect(store.isHabitCompletedOn('todo_1', fixedNow.toLocal()), isTrue);
      expect(
        store.habitStreakDays('todo_1', asOfLocal: fixedNow.toLocal()),
        greaterThanOrEqualTo(1),
      );
    },
  );

  test('QuickNote converts to PaymentLog and answerNaturalQuery finds it', () {
    final store = TdayStore(clock: () => fixedNow, seed: false);
    store.addQuickNote('성수 베이글', amount: 6500, mood: '😊');
    expect(store.quickNotes.length, 1);

    final pay = store.convertQuickNoteToPayment(store.quickNotes.first.id);
    expect(pay, isNotNull);
    expect(pay!.amount, 6500);

    final answer = store.answerNaturalQuery('베이글');
    expect(answer, contains('성수 베이글'));
  });
}
