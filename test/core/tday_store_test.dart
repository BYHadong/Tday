import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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

  test('full toJson/loadFromJson round-trips all collections and fields', () {
    final store = TdayStore(seed: true);
    store.updateAppSettings(
      store.appSettings.copyWith(
        pinCodeHash: 'hash_123',
        isAppLockEnabled: true,
      ),
    );
    store.upsertPairedDevice(
      const PairedDevice(
        id: 'dev_test',
        name: 'Test PC',
        platform: 'windows',
        host: '192.168.0.10',
        port: 8080,
      ),
    );

    final json = store.toJson();
    expect(json['schemaVersion'], 3);

    final restored = TdayStore(seed: false);
    restored.loadFromJson(json);

    expect(restored.appSettings.pinCodeHash, 'hash_123');
    expect(restored.categories.length, store.categories.length);
    expect(restored.activities.length, store.activities.length);
    expect(restored.payments.length, store.payments.length);
    expect(restored.subscriptions.length, store.subscriptions.length);
    expect(restored.budgets.length, store.budgets.length);
    expect(restored.todos.length, store.todos.length);
    expect(restored.habitLogs.length, store.habitLogs.length);
    expect(restored.quickNotes.length, store.quickNotes.length);
    expect(restored.routineTemplates.length, store.routineTemplates.length);
    expect(restored.rawNotifications.length, store.rawNotifications.length);
    expect(restored.pairedDevices.length, store.pairedDevices.length);

    restored.wipeAllData();
    expect(restored.appSettings.pinCodeHash, isNull);
    expect(restored.categories, isNotEmpty);
  });

  test('upsertBudget deduplicates and budgetProgress includes subscriptions', () {
    final store = TdayStore(seed: true);
    final now = DateTime.now().toLocal();
    final monthKey =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';

    store.upsertBudget(
      Budget(
        id: 'bud_dup_1',
        categoryId: 'cat_food',
        monthKey: monthKey,
        limitAmount: 500000,
      ),
    );
    final foodBudgets = store.budgets
        .where((b) => b.categoryId == 'cat_food' && b.monthKey == monthKey)
        .toList();
    expect(foodBudgets.length, 1);
    expect(foodBudgets.first.limitAmount, 500000);

    final subProgress = store.budgetProgress('cat_sub', monthKey);
    expect(subProgress.spent, 18200);
  });

  test(
    'queryLocalAi handles structured queries and crossesLocalMidnight works',
    () {
      final store = TdayStore(seed: true);
      final topRes = store.queryLocalAi('상위 지출');
      expect(topRes.answer, contains('상위 지출'));
      expect(topRes.citations, isNotEmpty);

      final cancelRes = store.queryLocalAi('취소된 결제');
      expect(cancelRes.answer, contains('없습니다'));

      final studyRes = store.queryLocalAi('학습 시간');
      expect(studyRes.answer, contains('총'));
      expect(studyRes.citations, isNotEmpty);

      final start = DateTime(2026, 5, 1, 23, 30);
      final end = DateTime(2026, 5, 2, 6, 30);
      final block = ActivityBlock(
        id: 'night_1',
        title: 'Sleep',
        startUtc: start.toUtc(),
        endUtc: end.toUtc(),
        categoryId: 'cat_sleep',
        updatedAtUtc: start.toUtc(),
      );
      expect(block.crossesLocalMidnight, isTrue);
      expect(block.crossesMidnight, isTrue);

      final cafeRes = store.queryLocalAi('성수동 카페');
      expect(cafeRes.citations, isNotEmpty);
      expect(cafeRes.answer, contains('스타벅스 성수역점'));
      // Every word must match: the 성수 restaurant is not a 카페.
      expect(cafeRes.answer, isNot(contains('김치찌개')));

      final cafeTotalRes = store.queryLocalAi('성수동 카페에서 쓴 총금액 알려줘');
      expect(cafeTotalRes.answer, contains('4,800원'));
      expect(cafeTotalRes.citations, isNotEmpty);
    },
  );

  test('jsonDecode(jsonEncode(store.toJson())) string round-trip preserves all state', () {
    final store = TdayStore(seed: true);
    store.setThemeMode(ThemeMode.dark);
    final encoded = jsonEncode(store.toJson());
    final decoded = jsonDecode(encoded) as Map<String, dynamic>;

    final restored = TdayStore();
    restored.loadFromJson(decoded);

    expect(restored.budgets.length, store.budgets.length);
    expect(restored.subscriptions.length, store.subscriptions.length);
    expect(restored.quickNotes.length, store.quickNotes.length);
    expect(restored.categories.length, store.categories.length);
    expect(restored.todos.length, store.todos.length);
    expect(restored.habitLogs.length, store.habitLogs.length);
    expect(restored.routineTemplates.length, store.routineTemplates.length);
    expect(restored.rawNotifications.length, store.rawNotifications.length);
    expect(restored.changeLogs.length, store.changeLogs.length);
    expect(restored.pairedDevices.length, store.pairedDevices.length);
    expect(restored.llmConfig.provider, store.llmConfig.provider);
    expect(restored.appSettings.languageCode, store.appSettings.languageCode);
    expect(restored.themeMode, ThemeMode.dark);
  });

  test('coalesces onPersist across synchronous bulk commits', () async {
    var persistCalls = 0;
    final store = TdayStore(
      seed: false,
      onPersist: (_) async {
        persistCalls++;
      },
    );
    for (var i = 0; i < 50; i++) {
      store.upsertPayment(
        PaymentLog(
          id: 'bulk_$i',
          amount: 1000 + i,
          merchant: '테스트$i',
          categoryId: 'cat_food',
          timestampUtc: DateTime.utc(2026, 3, 1, 10, 0),
        ),
      );
    }
    await Future<void>.delayed(Duration.zero);
    expect(persistCalls, 1);
    expect(store.payments.length, 50);
  });

  test('persists reservations, locationVisits, and reminderOverrides', () {
    final store = TdayStore(seed: true);
    expect(store.reservations.any((r) => r.id == 'res_dental_1'), isTrue);
    expect(store.approveReservation('res_dental_1'), isTrue);
    expect(
      store.reservations
          .firstWhere((r) => r.id == 'res_dental_1')
          .sourceVersion,
      SourceVersion.userEdited,
    );
    store.setReminderEnabled('res_dental_1', false);
    store.upsertLocationVisit(
      LocationVisit(
        id: 'visit_1',
        placeName: '강남역 치과',
        latitude: 37.4979,
        longitude: 127.0276,
        arrivedAtUtc: DateTime.utc(2026, 3, 1, 5, 0),
      ),
    );

    final restored = TdayStore(seed: false)..loadFromJson(store.toJson());
    expect(restored.reservations.length, store.reservations.length);
    expect(restored.reminderOverrides['res_dental_1'], isFalse);
    expect(restored.locationVisits.single.placeName, '강남역 치과');
  });

  test('mergeSyncPayload protects userEdited from aiDraft and propagates tombstones', () {
    final baseTime = DateTime.utc(2026, 3, 1, 9, 0);
    final local = TdayStore(seed: false);
    local.upsertActivity(
      ActivityBlock(
        id: 'act_sync_1',
        title: '사용자 수정',
        startUtc: baseTime,
        endUtc: baseTime.add(const Duration(hours: 1)),
        categoryId: 'cat_work',
        sourceVersion: SourceVersion.userEdited,
        updatedAtUtc: baseTime,
      ),
    );

    final result = local.mergeSyncPayload({
      'activities': [
        ActivityBlock(
          id: 'act_sync_1',
          title: 'AI 덮어쓰기 시도',
          startUtc: baseTime,
          endUtc: baseTime.add(const Duration(hours: 1)),
          categoryId: 'cat_work',
          sourceVersion: SourceVersion.aiDraft,
          updatedAtUtc: baseTime.add(const Duration(minutes: 10)),
        ).toJson(),
      ],
    });

    expect(result.protectedCount, 1);
    expect(result.acceptedCount, 0);
    expect(local.activities.single.title, '사용자 수정');
  });

  test('TdayStore(seed: false) has 12 default categories and 0 demo items', () {
    final store = TdayStore(seed: false);
    expect(store.categories.length, 12);
    expect(
      store.categories.map((c) => c.id),
      containsAll(['cat_shopping', 'cat_medical', 'cat_leisure']),
    );
    expect(store.activities, isEmpty);
    expect(store.payments, isEmpty);
    expect(store.todos, isEmpty);
  });

  test('purgeDemoSeedData removes demo records and preserves user records', () {
    final store = TdayStore(seed: true);
    store.upsertPayment(
      PaymentLog(
        id: 'user_pay_1',
        amount: 5000,
        merchant: '내 결제',
        categoryId: 'cat_food',
        timestampUtc: DateTime.utc(2026, 3, 1, 10),
      ),
    );
    expect(store.purgeDemoSeedData(), isTrue);
    expect(store.activities, isEmpty);
    expect(store.payments.map((p) => p.id), ['user_pay_1']);
    expect(store.todos, isEmpty);
    expect(store.categories.length, 12);
  });

  test('clearGoogleCalendarSyncToken clears stored syncToken', () {
    final store = TdayStore(seed: false);
    store.setGoogleSyncState(syncToken: 'tok_123');
    expect(store.googleCalendarSyncToken, 'tok_123');
    store.clearGoogleCalendarSyncToken();
    expect(store.googleCalendarSyncToken, isNull);
  });
}
