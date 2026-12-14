import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/search/search.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

void main() {
  Widget wrap(Widget child, {Size size = const Size(390, 844)}) {
    return MediaQuery(
      data: MediaQueryData(size: size),
      child: MaterialApp(
        theme: TdayTheme.light,
        home: SizedBox(width: size.width, height: size.height, child: child),
      ),
    );
  }

  testWidgets('AiSearchScreen runs suggested prompt and invokes citation tap', (
    tester,
  ) async {
    final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));
    final router = await tester.pumpRoutedScreen(
      const AiSearchScreen(),
      store: store,
    );

    expect(find.text('로컬 AI 검색 / 회고'), findsOneWidget);
    await tester.tap(find.text('성수동 카페'));
    await tester.pumpAndSettle();

    expect(find.text('"성수동 카페" 검색 결과'), findsOneWidget);
    expect(find.textContaining('스타벅스 성수역점'), findsWidgets);
    final citationFinder = find.byIcon(Icons.link);
    expect(citationFinder, findsWidgets);
    final chip = find.ancestor(
      of: citationFinder.first,
      matching: find.byType(ActionChip),
    );
    await tester.ensureVisible(chip);
    await tester.tap(chip, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(currentPath(router), TdayRoute.ledger);
  });

  testWidgets(
    'AiSearchScreen handles 취소된 결제 확인 with 0 and 1 cancelled payments',
    (tester) async {
      final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));
      await tester.pumpRoutedScreen(const AiSearchScreen(), store: store);

      await tester.enterText(find.byType(TextField), '취소된 결제 확인');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.text('조건에 해당하는 근거 레코드가 없습니다.'), findsOneWidget);
      expect(find.text('가계부에서 전체 결제 확인'), findsOneWidget);

      store.upsertPayment(
        PaymentLog(
          id: 'p_cancel_1',
          merchant: '취소 테스트 상점',
          amount: 9900,
          categoryId: 'cat_food',
          timestampUtc: DateTime.utc(2026, 12, 11, 10),
          isCancelled: true,
        ),
      );

      await tester.enterText(find.byType(TextField), '취소된 결제 확인');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.textContaining('취소 테스트 상점'), findsWidgets);
      expect(find.byIcon(Icons.link), findsWidgets);
    },
  );

  testWidgets('AiSearchScreen renders wide layout and empty state', (
    tester,
  ) async {
    final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));

    await tester.pumpTday(
      store: store,
      wrap(AiSearchScreen(), size: const Size(1440, 900)),
    );

    expect(find.text('이번 주 지출 TOP 3'), findsOneWidget);

    tester.setTdayUiState(UiStateMode.empty);
    await tester.pumpAndSettle();
    expect(find.text('검색할 기록이 아직 없습니다'), findsOneWidget);
  });

  testWidgets('가계부에서 전체 결제 확인 pushes the ledger so back returns', (
    tester,
  ) async {
    final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));
    final router = await tester.pumpRoutedScreen(
      const AiSearchScreen(),
      store: store,
    );

    await tester.enterText(find.byType(TextField), '취소된 결제 확인');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('가계부에서 전체 결제 확인'));
    await tester.pumpAndSettle();
    expect(currentPath(router), TdayRoute.ledger);

    router.pop();
    await tester.pumpAndSettle();
    expect(currentPath(router), '/');
    expect(find.text('로컬 AI 검색 / 회고'), findsOneWidget);
  });
}
