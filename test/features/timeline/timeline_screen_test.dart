import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/features/timeline/presentation/timeline_screen.dart';
import 'package:tday/theme/tday_theme.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 12, 12, 10, 0);

  Widget wrap(Widget child) {
    return MaterialApp(
      theme: TdayTheme.light,
      darkTheme: TdayTheme.dark,
      home: child,
    );
  }

  testWidgets('TimelineScreen renders mobile tray bar on narrow 390x844', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = TdayStore(clock: () => fixedNow);
    await tester.pumpWidget(
      wrap(TimelineScreen(store: store, clock: () => fixedNow)),
    );

    expect(find.text('템플릿'), findsOneWidget);
    expect(find.textContaining('수집된 결제 알림'), findsOneWidget);
    expect(find.text('연결하기'), findsOneWidget);
  });

  testWidgets('TimelineScreen renders side notification tray on wide 1440x900', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = TdayStore(clock: () => fixedNow);
    await tester.pumpWidget(
      wrap(TimelineScreen(store: store, clock: () => fixedNow)),
    );

    expect(find.text('수동 지출 추가'), findsOneWidget);
    expect(find.textContaining('수집된 결제 알림'), findsOneWidget);
  });

  testWidgets('TimelineScreen renders empty state when day has no blocks', (
    tester,
  ) async {
    final store = TdayStore(clock: () => fixedNow, seed: false);
    await tester.pumpWidget(
      wrap(TimelineScreen(store: store, clock: () => fixedNow)),
    );

    expect(find.text('이 날의 일과가 없습니다'), findsOneWidget);
  });
}
