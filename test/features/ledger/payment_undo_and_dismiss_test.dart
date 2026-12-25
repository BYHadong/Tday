import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/data/tday_store_sync.dart';
import 'package:tday/core/domain/domain.dart';

void main() {
  test(
    'dismissPaymentLink hides from linking tray without deleting ledger row',
    () {
      var now = DateTime.utc(2026, 12, 25, 1, 0);
      final store = TdayStore(clock: () => now, seed: false);

      final payment = PaymentLog(
        id: 'pay_1',
        timestampUtc: now,
        amount: 5500,
        merchant: '스타벅스',
        categoryId: 'cat_food',
      );
      store.upsertPayment(payment);

      now = now.add(const Duration(seconds: 10));
      expect(store.dismissPaymentLink('pay_1'), isTrue);

      final afterDismiss = store.payments.singleWhere((p) => p.id == 'pay_1');
      expect(afterDismiss.isDeleted, isFalse);
      expect(afterDismiss.skipActivityLink, isTrue);

      // Undo dismiss
      now = now.add(const Duration(seconds: 10));
      expect(store.restorePaymentLinkDismiss('pay_1'), isTrue);
      final afterUndo = store.payments.singleWhere((p) => p.id == 'pay_1');
      expect(afterUndo.skipActivityLink, isFalse);
    },
  );

  test(
    'restorePayment restores soft-deleted payment and updates timestamp',
    () {
      var now = DateTime.utc(2026, 12, 25, 2, 0);
      final store = TdayStore(clock: () => now, seed: false);

      store.upsertPayment(
        PaymentLog(
          id: 'pay_del',
          timestampUtc: now,
          amount: 12000,
          merchant: '김치찌개',
          categoryId: 'cat_food',
        ),
      );
      now = now.add(const Duration(seconds: 5));
      store.deletePayment('pay_del');
      expect(store.payments.where((p) => p.id == 'pay_del'), isEmpty);

      now = now.add(const Duration(seconds: 5));
      expect(store.restorePayment('pay_del'), isTrue);
      final restored = store.payments.singleWhere((p) => p.id == 'pay_del');
      expect(restored.isDeleted, isFalse);
      expect(restored.updatedAtUtc, now);
    },
  );

  test('revertChangeLog reverts the newest entry at index 0', () {
    var now = DateTime.utc(2026, 12, 25, 3, 0);
    final store = TdayStore(clock: () => now, seed: false);

    store.upsertPayment(
      PaymentLog(
        id: 'p_old',
        timestampUtc: now,
        amount: 1000,
        merchant: '편의점',
        categoryId: 'cat_food',
      ),
    );
    store.deletePayment('p_old');

    now = now.add(const Duration(seconds: 5));
    store.upsertPayment(
      PaymentLog(
        id: 'p_new',
        timestampUtc: now,
        amount: 9000,
        merchant: '서점',
        categoryId: 'cat_other',
      ),
    );
    store.deletePayment('p_new');

    expect(store.changeLogs.first.entityId, 'p_new');
    expect(store.revertChangeLog(store.changeLogs.first.id), isTrue);
    expect(store.payments.any((p) => p.id == 'p_new'), isTrue);
    expect(store.payments.any((p) => p.id == 'p_old'), isFalse);
  });

  test(
    'sync merge detects skipActivityLink change when updatedAtUtc is null',
    () {
      final ts = DateTime.utc(2026, 12, 25, 4, 0);
      final local = <PaymentLog>[
        PaymentLog(
          id: 'p_sync',
          timestampUtc: ts,
          amount: 4500,
          merchant: '이디야',
          categoryId: 'cat_food',
        ),
      ];
      final res = TdayStoreSyncHelper.mergePayments(
        local: local,
        raw: [local.first.copyWith(skipActivityLink: true).toJson()],
      );
      expect(res.accepted, 1);
      expect(local.first.skipActivityLink, isTrue);
    },
  );
}
