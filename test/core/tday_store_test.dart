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
}
