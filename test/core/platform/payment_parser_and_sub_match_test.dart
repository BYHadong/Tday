import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/pairing/data/collected_data_ingest.dart';

void main() {
  group('PaymentNotificationParser merchant key-value extraction', () {
    test('extracts clean merchant from noisy card SMS with 가맹점명 label', () {
      final parsed = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.messaging',
        title: '[Web발신] 신한카드 승인',
        text: '배*찬 - 승인금액: 14,900원 ) - 승인일시: - 가맹점명: 구글페이먼트',
      );
      expect(parsed, isNotNull);
      expect(parsed!.amount, 14900);
      expect(parsed.merchant, '구글페이먼트');
    });

    test('supports full-width colon and alternate labels like 사용처 / 결제처', () {
      final parsedA = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.messaging',
        title: '[Web발신] 국민카드',
        text: '승인 11,000원 | 사용처：스타벅스 강남역점 | 일시불',
      );
      expect(parsedA, isNotNull);
      expect(parsedA!.merchant, '스타벅스 강남역점');

      final parsedB = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.messaging',
        title: '[Web발신] 현대카드',
        text: '결제 4,900원 / 결제처: 네이버파이낸셜(주) 결제 완료',
      );
      expect(parsedB, isNotNull);
      expect(parsedB!.merchant, '네이버파이낸셜(주)');
    });

    test(
      'preserves long realistic merchant names beyond 36 chars up to 60',
      () {
        const longMerchant = '서울특별시 강남구 테헤란로 프리미엄 커피 로스터리 스페셜티 바';
        final parsed = PaymentNotificationParser.parse(
          packageName: 'com.samsung.android.messaging',
          title: '[Web발신] 우리카드 승인',
          text: '승인 6,500원 - 가맹점명: $longMerchant',
        );
        expect(parsed, isNotNull);
        expect(parsed!.merchant, longMerchant);
      },
    );
  });

  group('PaymentNotificationParser.matchSubscription', () {
    final youtubeSub = Subscription(
      id: 'sub_yt',
      name: 'YouTube Premium',
      amount: 14900,
      billingDay: 15,
      categoryId: 'cat_sub',
      isActive: true,
      nextBillingDateUtc: DateTime.utc(2026, 4, 15),
    );

    final naverSub = Subscription(
      id: 'sub_naver',
      name: '네이버플러스 멤버십',
      amount: 4900,
      billingDay: 1,
      categoryId: 'cat_sub',
      isActive: true,
      nextBillingDateUtc: DateTime.utc(2026, 5, 1),
    );

    final icloudSub = Subscription(
      id: 'sub_icloud',
      name: 'iCloud+',
      amount: 3300,
      billingDay: 31,
      categoryId: 'cat_sub',
      isActive: true,
      nextBillingDateUtc: DateTime.utc(2026, 3, 31),
    );

    final yearlySub = Subscription(
      id: 'sub_yearly',
      name: 'Google One',
      amount: 24000,
      billingDay: 10,
      billingMonth: 5,
      billingCycle: SubscriptionBillingCycle.yearly,
      categoryId: 'cat_sub',
      isActive: true,
      nextBillingDateUtc: DateTime.utc(2026, 5, 10),
    );

    final inactiveSub = youtubeSub.copyWith(
      id: 'sub_inactive',
      isActive: false,
    );

    test('matches alias 구글페이먼트 to YouTube Premium within ±3% tolerance', () {
      final matched = PaymentNotificationParser.matchSubscription(
        merchant: '구글페이먼트',
        amount: 15200, // ~+2.0% FX/rounding difference
        timestampUtc: DateTime(2026, 4, 16, 10).toUtc(),
        subscriptions: [youtubeSub, naverSub],
      );
      expect(matched?.id, 'sub_yt');
    });

    test('rejects amount outside ±3% tolerance', () {
      final matched = PaymentNotificationParser.matchSubscription(
        merchant: '구글페이먼트',
        amount: 16000, // ~+7.4%
        timestampUtc: DateTime(2026, 4, 15, 10).toUtc(),
        subscriptions: [youtubeSub],
      );
      expect(matched, isNull);
    });

    test('handles month-end wraparound (31 <-> 1/2)', () {
      final matchedNaver = PaymentNotificationParser.matchSubscription(
        merchant: '네이버파이낸셜',
        amount: 4900,
        timestampUtc: DateTime(2026, 3, 31, 12).toUtc(),
        subscriptions: [naverSub],
      );
      expect(matchedNaver?.id, 'sub_naver');

      final matchedIcloud = PaymentNotificationParser.matchSubscription(
        merchant: 'APPLE.COM/BILL',
        amount: 3300,
        timestampUtc: DateTime(2026, 4, 2, 12).toUtc(),
        subscriptions: [icloudSub],
      );
      expect(matchedIcloud?.id, 'sub_icloud');
    });

    test('checks billingMonth for yearly subscriptions', () {
      final wrongMonth = PaymentNotificationParser.matchSubscription(
        merchant: '구글페이먼트',
        amount: 24000,
        timestampUtc: DateTime(2026, 4, 10, 12).toUtc(),
        subscriptions: [yearlySub],
      );
      expect(wrongMonth, isNull);

      final rightMonth = PaymentNotificationParser.matchSubscription(
        merchant: '구글페이먼트',
        amount: 24000,
        timestampUtc: DateTime(2026, 5, 11, 12).toUtc(),
        subscriptions: [yearlySub],
      );
      expect(rightMonth?.id, 'sub_yearly');
    });

    test('ignores inactive subscriptions and ambiguous ties', () {
      final inactiveResult = PaymentNotificationParser.matchSubscription(
        merchant: '구글페이먼트',
        amount: 14900,
        timestampUtc: DateTime(2026, 4, 15, 12).toUtc(),
        subscriptions: [inactiveSub],
      );
      expect(inactiveResult, isNull);

      final duplicate = youtubeSub.copyWith(id: 'sub_yt_2');
      final tieResult = PaymentNotificationParser.matchSubscription(
        merchant: '구글페이먼트',
        amount: 14900,
        timestampUtc: DateTime(2026, 4, 15, 12).toUtc(),
        subscriptions: [youtubeSub, duplicate],
      );
      expect(tieResult, isNull);
    });
  });

  group('PaymentLog.subscriptionId JSON compatibility', () {
    test('round-trips subscriptionId and tolerates legacy JSON without it', () {
      final log = PaymentLog(
        id: 'p1',
        timestampUtc: DateTime.utc(2026, 4, 15, 12),
        amount: 14900,
        merchant: '구글페이먼트',
        categoryId: 'cat_sub',
        subscriptionId: 'sub_yt',
      );
      final encoded = log.toJson();
      expect(encoded['subscriptionId'], 'sub_yt');
      final decoded = PaymentLog.fromJson(encoded);
      expect(decoded.subscriptionId, 'sub_yt');

      final legacy = Map<String, Object?>.from(encoded)
        ..remove('subscriptionId');
      final decodedLegacy = PaymentLog.fromJson(legacy);
      expect(decodedLegacy.subscriptionId, isNull);
    });
  });

  group('ingestCollectedData automatic subscription linking', () {
    test(
      'links parsed notification payment to matching active subscription',
      () async {
        final store = TdayStore(seed: false);
        store.upsertCategory(
          Category(
            id: 'cat_sub_auto',
            name: '구독',
            type: CategoryType.expense,
            tone: TdayTone.values.first,
          ),
        );
        const subCatId = 'cat_sub_auto';
        store.upsertSubscription(
          Subscription(
            id: 'sub_yt_auto',
            name: 'YouTube Premium',
            amount: 14900,
            billingDay: 15,
            categoryId: subCatId,
            isActive: true,
            nextBillingDateUtc: DateTime.utc(2026, 4, 15),
          ),
        );
        final bridge = SimulatedCollectorBridge(
          listenerEnabled: true,
          initialNotifications: [
            CapturedNotification(
              id: 'notif_yt_1',
              packageName: 'com.samsung.android.messaging',
              title: '[Web발신] 신한카드 승인',
              text: '배*찬 - 승인금액: 14,900원 ) - 승인일시: - 가맹점명: 구글페이먼트',
              postedAtUtc: DateTime(2026, 4, 15, 9, 30).toUtc(),
            ),
          ],
        );

        await ingestCollectedData(store, bridge);

        final drafted = store.payments.where(
          (p) => p.id == 'pay_notif_notif_yt_1',
        );
        expect(drafted, hasLength(1));
        expect(drafted.first.merchant, '구글페이먼트');
        expect(drafted.first.subscriptionId, 'sub_yt_auto');
        expect(drafted.first.categoryId, subCatId);
        expect(drafted.first.memo, contains('구독 자동매칭: YouTube Premium'));
      },
    );
  });
}
