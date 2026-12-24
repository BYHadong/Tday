import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/widgets/ledger_stats_title_tabs.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
import 'package:tday/features/ledger/presentation/ledger_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../helpers/tday_test_app.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: TdayTheme.light,
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'LedgerScreen shows LedgerStatsTitleTabs below 1024 and hides 분석 button',
    (tester) async {
      final store = TdayStore(clock: () => DateTime(2026, 12, 24, 12, 0));

      for (final size in const [Size(390, 844), Size(800, 1200)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpTday(_wrap(const LedgerScreen()), store: store);
        await tester.pumpAndSettle();

        expect(find.byType(LedgerStatsTitleTabs), findsOneWidget);
        expect(
          find.byKey(const ValueKey('ledger_hero_stats_btn')),
          findsNothing,
        );
        expect(find.text('분석'), findsNothing);
        expect(tester.takeException(), isNull);
      }

      await tester.binding.setSurfaceSize(const Size(1440, 900));
      await tester.pumpTday(_wrap(const LedgerScreen()), store: store);
      await tester.pumpAndSettle();
      expect(find.byType(LedgerStatsTitleTabs), findsNothing);
      expect(find.byKey(const ValueKey('ledger_hero_stats_btn')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'HomeScreen at 800x1200 aligns timeline and upcoming todo cards to equal height',
    (tester) async {
      final store = TdayStore(clock: () => DateTime(2026, 12, 24, 12, 0));
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpTday(
        _wrap(HomeScreen(clock: () => DateTime(2026, 12, 24, 12, 0))),
        store: store,
      );
      await tester.pumpAndSettle();

      final timelineCard = find.ancestor(
        of: find.text('오늘의 타임라인'),
        matching: find.byType(Card),
      );
      final todosCard = find.ancestor(
        of: find.textContaining('다가오는 Todo'),
        matching: find.byType(Card),
      );
      expect(timelineCard, findsOneWidget);
      expect(todosCard, findsOneWidget);

      final timelineHeight = tester.getSize(timelineCard).height;
      final todosHeight = tester.getSize(todosCard).height;
      expect((timelineHeight - todosHeight).abs(), lessThanOrEqualTo(1.0));
      expect(tester.takeException(), isNull);
    },
  );
}
