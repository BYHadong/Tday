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
    final citationFinder = find.byIcon(Icons.link);
    if (citationFinder.evaluate().isNotEmpty) {
      final chip = find.ancestor(
        of: citationFinder.first,
        matching: find.byType(ActionChip),
      );
      await tester.ensureVisible(chip);
      await tester.tap(chip, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(currentPath(router), anyOf(TdayRoute.ledger, TdayRoute.timeline));
    }
  });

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
}
