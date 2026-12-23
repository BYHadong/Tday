import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/pairing/data/collected_data_ingest.dart';

void main() {
  group('PaymentNotificationParser', () {
    test('captures finance app payment and strips balance/cumulative', () {
      final parsed = PaymentNotificationParser.parse(
        packageName: 'com.shcard.smartpay',
        title: '신한카드',
        text: '[신한카드] 일시불 14,500원 스타벅스 강남점 승인 12/24 10:15 누적 320,000원',
      );
      expect(parsed, isNotNull);
      expect(parsed!.channel, PaymentNotificationChannel.financeApp);
      expect(parsed.amount, 14500);
      expect(parsed.merchant, contains('스타벅스'));
      expect(parsed.isIncome, isFalse);
      expect(parsed.isCancellation, isFalse);
    });

    test('captures SMS [Web발신] financial notification', () {
      final parsed = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.messaging',
        title: '1544-7200',
        text: '[Web발신] 신한체크 8,900원 GS25 역삼점 승인 잔액 150,000원',
      );
      expect(parsed, isNotNull);
      expect(parsed!.channel, PaymentNotificationChannel.sms);
      expect(parsed.amount, 8900);
      expect(parsed.isIncome, isFalse);
    });

    test('captures KakaoTalk official financial AlimTalk only', () {
      final alimtalk = PaymentNotificationParser.parse(
        packageName: 'com.kakao.talk',
        title: '카카오뱅크 알림톡',
        text: '입금 250,000원 정산금 이체 잔액 1,250,000원',
      );
      expect(alimtalk, isNotNull);
      expect(alimtalk!.channel, PaymentNotificationChannel.kakaoAlimtalk);
      expect(alimtalk.amount, 250000);
      expect(alimtalk.isIncome, isTrue);

      final personalChat = PaymentNotificationParser.parse(
        packageName: 'com.kakao.talk',
        title: '김철수',
        text: '야 어제 밥값 15,000원 결제한거 보냈어 승인 확인해봐',
      );
      expect(personalChat, isNull);
    });

    test('blocks promotional/reward/statement noise', () {
      final promo = PaymentNotificationParser.parse(
        packageName: 'viva.republica.toss',
        title: '토스',
        text: '포인트 적립 이벤트! 지금 5,000원 캐시백 받아가세요',
      );
      expect(promo, isNull);

      final statement = PaymentNotificationParser.parse(
        packageName: 'com.hyundaicard.appcard',
        title: '현대카드',
        text: '12월 이용대금명세서 도착 안내 420,000원 청구',
      );
      expect(statement, isNull);
    });

    test('respects per-channel toggles', () {
      const noSms = NotificationCollectionPrefs(smsEnabled: false);
      final sms = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.messaging',
        title: '1544-7200',
        text: '[Web발신] 신한카드 12,000원 승인',
        prefs: noSms,
      );
      expect(sms, isNull);
    });
  });

  group('ingestCollectedData 3-minute dedup & income', () {
    test('deduplicates cross-app payments within 3 minutes and ignores personal KakaoTalk', () async {
      final store = TdayStore(seed: false);
      final baseTime = DateTime.utc(2026, 12, 24, 3, 0, 0);
      final bridge = SimulatedCollectorBridge(
        initialNotifications: [
          CapturedNotification(
            id: 'n1',
            packageName: 'com.samsung.android.spay',
            title: '삼성페이',
            text: '[삼성페이] 4,500원 컴포즈커피 결제',
            postedAtUtc: baseTime,
          ),
          CapturedNotification(
            id: 'n2',
            packageName: 'com.shcard.smartpay',
            title: '신한카드',
            text: '신한카드 4,500원 컴포즈커피 승인',
            postedAtUtc: baseTime.add(const Duration(seconds: 45)),
          ),
          CapturedNotification(
            id: 'n3',
            packageName: 'com.kakao.talk',
            title: '홍길동',
            text: '오늘 4,500원 결제했어',
            postedAtUtc: baseTime.add(const Duration(minutes: 1)),
          ),
          CapturedNotification(
            id: 'n4',
            packageName: 'com.kakaobank.channel',
            title: '카카오뱅크',
            text: '입금 30,000원 홍길동',
            postedAtUtc: baseTime.add(const Duration(minutes: 2)),
          ),
        ],
      );

      await ingestCollectedData(store, bridge);

      // Personal KakaoTalk is never stored in rawNotifications.
      expect(store.rawNotifications.length, 3);
      // Samsung Pay + Shinhan Card deduplicated to 1 expense + 1 income.
      expect(store.payments.length, 2);
      final expense = store.payments.firstWhere((p) => !p.isIncome);
      final income = store.payments.firstWhere((p) => p.isIncome);
      expect(expense.amount, 4500);
      expect(expense.effectiveAmount, 4500);
      expect(income.amount, 30000);
      expect(income.effectiveAmount, 0);
    });
  });

  group('Samsung Pay / Samsung Wallet formats', () {
    test('parses Samsung Wallet phrasing without card name', () {
      final parsed = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.spay',
        title: '삼성월렛',
        text: '스타벅스 강남점 4,500원 결제되었습니다.',
      );
      expect(parsed, isNotNull);
      expect(parsed!.amount, 4500);
      expect(parsed.merchant, '스타벅스 강남점');
      expect(parsed.sourceLabel, '삼성월렛');
      expect(parsed.category, '카페');
    });

    test('parses bracketed merchant format from Samsung Pay', () {
      final parsed = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.spay',
        title: '삼성페이',
        text: '[컴포즈커피]에서 3,000원이 결제되었습니다.',
      );
      expect(parsed, isNotNull);
      expect(parsed!.amount, 3000);
      expect(parsed.merchant, '컴포즈커피');
      expect(parsed.sourceLabel, '삼성페이');
      expect(parsed.category, '카페');
    });

    test(
      'parses verb-less Samsung Wallet push (merchant title + amount text)',
      () {
        final parsed = PaymentNotificationParser.parse(
          packageName: 'com.samsung.android.spay',
          title: 'GS25 역삼점',
          text: '1,500원',
        );
        expect(parsed, isNotNull);
        expect(parsed!.amount, 1500);
        expect(parsed.merchant, 'GS25 역삼점');
        expect(parsed.category, '쇼핑');
      },
    );

    test('parses won symbol cancellation from Samsung Wallet', () {
      final parsed = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.spay',
        title: '삼성월렛',
        text: '스타벅스 ₩4,500 결제 취소',
      );
      expect(parsed, isNotNull);
      expect(parsed!.amount, 4500);
      expect(parsed.merchant, '스타벅스');
      expect(parsed.isCancellation, isTrue);
    });

    test(
      'deduplicates simultaneous Samsung Wallet and Card SMS within 3 min',
      () async {
        final store = TdayStore(seed: false);
        final baseTime = DateTime.utc(2026, 12, 24, 4, 0, 0);
        final bridge = SimulatedCollectorBridge(
          initialNotifications: [
            CapturedNotification(
              id: 'spay_1',
              packageName: 'com.samsung.android.spay',
              title: '삼성월렛',
              text: '스타벅스 4,500원 결제되었습니다.',
              postedAtUtc: baseTime,
            ),
            CapturedNotification(
              id: 'sms_1',
              packageName: 'com.samsung.android.messaging',
              title: '1544-7200',
              text: '[Web발신] 신한카드 4,500원 스타벅스 승인',
              postedAtUtc: baseTime.add(const Duration(seconds: 20)),
            ),
          ],
        );

        await ingestCollectedData(store, bridge);

        expect(store.payments.length, 1);
        expect(store.payments.first.amount, 4500);
        expect(store.payments.first.merchant, '스타벅스');
      },
    );
  });
}
