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
}
