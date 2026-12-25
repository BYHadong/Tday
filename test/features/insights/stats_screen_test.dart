import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/insights/insights.dart';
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

  testWidgets('StatsScreen renders narrow layout and handles filter switch', (
    tester,
  ) async {
    final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));
    final router = await tester.pumpRoutedScreen(
      StatsScreen(clock: () => DateTime.utc(2026, 12, 11)),
      store: store,
    );

    expect(find.text('가계부'), findsOneWidget);
    expect(find.text('통계'), findsOneWidget);
    expect(find.text('PC 로컬 LLM 3축 누수 탐지'), findsNothing);
    expect(find.text('카테고리별 시간 vs 지출 비교'), findsOneWidget);
    expect(find.text('요일 × 시간대 소비·활동 히트맵'), findsOneWidget);

    await tester.tap(find.text('월간'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('리포트 내보내기'));
    await tester.pumpAndSettle();
    expect(currentPath(router), TdayRoute.exportImport);
  });

  testWidgets('StatsScreen renders wide layout and empty state', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));

      await tester.pumpTday(
        store: store,
        wrap(
          StatsScreen(clock: () => DateTime.utc(2026, 12, 11)),
          size: const Size(1440, 900),
        ),
      );

      expect(find.text('PC 로컬 LLM 3축 누수 탐지'), findsOneWidget);
      expect(find.text('카테고리별 시간 vs 지출 비교'), findsOneWidget);
      expect(find.text('요일 × 시간대 소비·활동 히트맵'), findsOneWidget);

      tester.setTdayUiState(UiStateMode.empty);
      await tester.pumpAndSettle();
      expect(find.text('분석할 기록이 아직 없습니다'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'StatsScreen renders filter segments without overflow on 390x844',
    (tester) async {
      final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));
      await tester.pumpTday(
        store: store,
        wrap(
          StatsScreen(clock: () => DateTime.utc(2026, 12, 11)),
          size: const Size(390, 844),
        ),
      );

      expect(find.text(StatsPeriod.custom.label), findsOneWidget);
      expect(find.text(StatsAxis.values.last.label), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
