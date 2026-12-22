import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/home/presentation/home_widgets.dart';
import 'package:tday/features/ledger/presentation/ledger_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

Widget _wrap(Widget child, {Size size = const Size(390, 844)}) {
  return MaterialApp(
    theme: TdayTheme.light,
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  testWidgets(
    'LedgerScreen renders narrow 390x844 with review banner and segments',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore();
      await tester.pumpTday(
        store: store,
        _wrap(LedgerScreen(), size: const Size(390, 844)),
      );

      expect(find.text('가계부'), findsOneWidget);
      expect(find.text('지출 내역'), findsOneWidget);
      expect(find.text('구독·고정비'), findsOneWidget);
      expect(find.text('정산·예산'), findsOneWidget);
      expect(find.textContaining('검토 필요'), findsOneWidget);

      await tester.tap(find.text('구독·고정비'));
      await tester.pumpAndSettle();
      expect(find.text('월 환산 총 고정 지출'), findsOneWidget);
      expect(find.text('구독 추가'), findsOneWidget);

      await tester.tap(find.text('정산·예산'));
      await tester.pumpAndSettle();
      expect(find.text('카테고리별 월 예산 집행 현황'), findsOneWidget);
      expect(find.text('예산 설정 및 수정'), findsOneWidget);
    },
  );

  testWidgets('LedgerScreen renders wide 1440x900 DataTable', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore();
    await tester.pumpTday(
      store: store,
      _wrap(LedgerScreen(), size: const Size(1440, 900)),
    );

    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('명세서 CSV 업로드'), findsOneWidget);
    expect(find.text('지출 추가'), findsOneWidget);
  });

  testWidgets('LedgerScreen renders empty state when UiStateMode.empty', (
    tester,
  ) async {
    final store = TdayStore();
    await tester.pumpTday(
      store: store,
      mode: UiStateMode.empty,
      _wrap(LedgerScreen()),
    );

    expect(find.text('가계부 내역이 없습니다'), findsOneWidget);
  });

  for (final size in const [Size(390, 844), Size(448, 997)]) {
    testWidgets(
      'LedgerScreen ${size.width.toInt()}x${size.height.toInt()} scrolls the last seed payment above the navigation bar',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(tdayRoutedApp(deepLink: '#/ledger'));
        await tester.pumpAndSettle();
        expect(find.byType(FloatingActionButton), findsNothing);

        await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
        await tester.pumpAndSettle();

        final amountRect = tester.getRect(find.text('-1,500원'));
        final navRect = tester.getRect(find.byType(NavigationBar));
        expect(amountRect.bottom, lessThanOrEqualTo(navRect.top));
      },
    );
  }

  testWidgets('LedgerScreen shows duplicate payment banner and merges all', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 11, 10, 0);
    final store = TdayStore(clock: () => now);
    store.upsertPayment(
      PaymentLog(
        id: 'dup_1',
        merchant: '중복테스트카페',
        amount: 4500,
        timestampUtc: now,
        categoryId: 'cat_food',
      ),
    );
    store.upsertPayment(
      PaymentLog(
        id: 'dup_2',
        merchant: '중복테스트카페',
        amount: 4500,
        timestampUtc: now.add(const Duration(minutes: 1)),
        categoryId: 'cat_food',
      ),
    );

    await tester.pumpRoutedScreen(
      Scaffold(body: LedgerScreen(clock: () => now)),
      store: store,
    );

    expect(find.text('중복 의심 결제 1건'), findsOneWidget);
    await tester.tap(find.text('병합 검토'));
    await tester.pumpAndSettle();

    expect(find.text('중복 결제 병합'), findsOneWidget);
    expect(find.text('1건 남기고 병합'), findsOneWidget);
    await tester.tap(find.text('모두 병합'));
    await tester.pumpAndSettle();

    expect(store.findDuplicatePayments(), isEmpty);
    expect(find.text('중복 의심 결제 1건'), findsNothing);
  });

  testWidgets(
    'Subscription tab separates monthly and yearly subscriptions, adds yearly subscription, and computes monthly-equivalent',
    (tester) async {
      final now = DateTime.utc(2026, 12, 11, 10, 0);
      for (final size in const [Size(390, 844), Size(1440, 900)]) {
        await tester.binding.setSurfaceSize(size);
        final store = TdayStore(seed: false, clock: () => now)
          ..upsertSubscription(
            Subscription(
              id: 'sub_m1',
              name: '넷플릭스',
              amount: 17000,
              billingDay: 15,
              categoryId: 'cat_sub',
              nextBillingDateUtc: DateTime.utc(2026, 12, 15),
            ),
          )
          ..upsertSubscription(
            Subscription(
              id: 'sub_y1',
              name: '애플원 연간',
              amount: 120000,
              billingDay: 20,
              billingMonth: 5,
              billingCycle: SubscriptionBillingCycle.yearly,
              categoryId: 'cat_sub',
              nextBillingDateUtc: DateTime.utc(2027, 5, 20),
            ),
          );

        await tester.pumpTday(
          store: store,
          _wrap(LedgerScreen(clock: () => now), size: size),
        );

        await tester.tap(find.text('구독·고정비'));
        await tester.pumpAndSettle();

        expect(find.text('월 환산 총 고정 지출'), findsOneWidget);
        expect(find.text('월간 구독 목록'), findsOneWidget);
        expect(find.text('연간 구독 목록 (별도 표기)'), findsOneWidget);
        expect(find.text('27,000원 / 월'), findsOneWidget);
        expect(find.text('17,000원 / 월'), findsWidgets);
        expect(find.text('120,000원 / 년'), findsWidgets);
        expect(find.textContaining('매월 15일'), findsOneWidget);
        expect(find.textContaining('2027년 5월 20일 결제 예정'), findsOneWidget);

        // Add a new yearly subscription via context-aware top button '구독 추가'
        await tester.ensureVisible(
          find.byKey(const ValueKey('ledger_add_subscription_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('ledger_add_subscription_btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('연간 구독'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, '서비스명 (예: 넷플릭스)'),
          '노션 플러스',
        );
        await tester.enterText(
          find.widgetWithText(TextField, '연간 결제 금액'),
          '120000',
        );
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();

        final created = store.subscriptions
            .where((s) => s.name == '노션 플러스')
            .firstOrNull;
        expect(created, isNotNull);
        expect(created!.billingCycle, SubscriptionBillingCycle.yearly);
        expect(created.amount, 120000);
        expect(store.monthlyTotalBudgetProgress('2026-12').spent, 37000);
      }
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets('Settlement tab toggles Dutch-pay payment to 완료됨', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 11, 10, 0);
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore(seed: false, clock: () => now)
      ..upsertPayment(
        PaymentLog(
          id: 'dutch_1',
          timestampUtc: now,
          amount: 40000,
          merchant: '홍대 곱창 (4인)',
          categoryId: 'cat_food',
          isDutchPay: true,
          originalTotalAmount: 40000,
          myShareAmount: 10000,
        ),
      );

    await tester.pumpTday(
      store: store,
      _wrap(LedgerScreen(clock: () => now), size: const Size(1440, 900)),
    );

    await tester.tap(find.text('정산·예산'));
    await tester.pumpAndSettle();

    expect(find.text('더치페이 · 공동 지출 정산 내역'), findsOneWidget);
    expect(find.text('정산 완료'), findsOneWidget);
    expect(find.text('30,000원'), findsOneWidget);

    await tester.tap(find.text('정산 완료'));
    await tester.pumpAndSettle();

    expect(find.text('완료됨'), findsOneWidget);
    expect(store.payments.first.isDutchSettled, isTrue);
  });

  testWidgets(
    'ManualExpenseAddDialog and SubscriptionEditDialog reject month outside 1..12 and day outside 1..31',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(seed: false);
      await tester.pumpTday(
        store: store,
        _wrap(LedgerScreen(), size: const Size(1440, 900)),
      );

      await tester.tap(find.text('지출 추가'));
      await tester.pumpAndSettle();

      final monthFinder = find.byKey(const ValueKey('expense_add_month_field'));
      await tester.ensureVisible(monthFinder);
      await tester.enterText(monthFinder, '13');
      await tester.pumpAndSettle();
      expect(find.text('월은 1~12 사이로 입력해 주세요.'), findsOneWidget);
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(store.payments, isEmpty);

      final dayFinder = find.byKey(const ValueKey('expense_add_day_field'));
      await tester.enterText(monthFinder, '12');
      await tester.enterText(dayFinder, '35');
      await tester.pumpAndSettle();
      expect(find.text('일은 1~31 사이로 입력해 주세요.'), findsOneWidget);

      await tester.enterText(dayFinder, '25');
      final merchantFinder = find.widgetWithText(TextField, '가맹점 / 내용');
      await tester.ensureVisible(merchantFinder);
      await tester.enterText(merchantFinder, '검증카페');
      await tester.enterText(find.widgetWithText(TextField, '금액'), '4500');
      await tester.pumpAndSettle();
      expect(find.text('일은 1~31 사이로 입력해 주세요.'), findsNothing);

      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(store.payments.any((p) => p.merchant == '검증카페'), isTrue);

      await tester.tap(find.text('구독·고정비'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ledger_add_subscription_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('연간 구독'));
      await tester.pumpAndSettle();

      final subMonthFinder = find.byKey(
        const ValueKey('sub_billing_month_field'),
      );
      final subDayFinder = find.byKey(const ValueKey('sub_billing_day_field'));
      await tester.ensureVisible(subMonthFinder);
      await tester.enterText(subMonthFinder, '0');
      await tester.pumpAndSettle();
      expect(find.text('월은 1~12 사이로 입력해 주세요.'), findsOneWidget);
      await tester.enterText(subMonthFinder, '5');
      await tester.enterText(subDayFinder, '32');
      await tester.pumpAndSettle();
      expect(find.text('일은 1~31 사이로 입력해 주세요.'), findsOneWidget);
    },
  );

  testWidgets(
    'UpcomingSubscriptionsCard rolls past billing dates forward and lists all active subscriptions',
    (tester) async {
      final nowLocal = DateTime(2026, 12, 23, 10, 0);
      final subs = [
        for (var i = 1; i <= 6; i++)
          Subscription(
            id: 'sub_$i',
            name: '구독서비스 $i',
            amount: 1000 * i,
            billingDay: i, // Dec 1..6 are in the past -> must roll to Jan 1..6
            categoryId: 'cat_sub',
            nextBillingDateUtc: DateTime(2026, 12, i).toUtc(),
          ),
      ];

      expect(
        subs.first.upcomingBillingDateLocal(nowLocal),
        DateTime(2027, 1, 1),
      );
      expect(subs.first.daysUntilNextBilling(nowLocal), 9);

      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SizedBox(
              height: 420,
              child: UpcomingSubscriptionsCard(
                subscriptions: subs,
                now: nowLocal,
                expandHeight: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('다가오는 구독 결제'), findsOneWidget);
      expect(find.text('6건'), findsOneWidget);
      expect(find.text('D-0'), findsNothing);
      expect(find.text('1월 1일 결제 예정'), findsOneWidget);
      expect(find.text('D-9'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('구독서비스 6'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('구독서비스 6'), findsOneWidget);
    },
  );
}
