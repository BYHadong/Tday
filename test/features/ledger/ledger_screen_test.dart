import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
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
      expect(find.text('월 환산 구독·고정비'), findsOneWidget);

      await tester.tap(find.text('정산·예산'));
      await tester.pumpAndSettle();
      expect(find.text('카테고리별 예산'), findsOneWidget);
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
    expect(find.text('+ 명세서 CSV'), findsOneWidget);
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
}
