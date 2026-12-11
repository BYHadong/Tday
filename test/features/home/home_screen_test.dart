import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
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

  testWidgets('HomeScreen renders rings, timeline, and todos on narrow 390x844', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = TdayStore(clock: () => fixedNow);
    await tester.pumpWidget(
      wrap(HomeScreen(store: store, clock: () => fixedNow)),
    );

    expect(find.text('월간 예산'), findsOneWidget);
    expect(find.text('오늘 활동시간'), findsOneWidget);
    expect(find.text('오늘의 타임라인'), findsOneWidget);
    expect(find.textContaining('다가오는 Todo'), findsOneWidget);
  });

  testWidgets('HomeScreen renders desktop trend and subscription cards on 1440x900', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = TdayStore(clock: () => fixedNow);
    await tester.pumpWidget(
      wrap(HomeScreen(store: store, clock: () => fixedNow)),
    );

    expect(find.text('주간 소비 트렌드'), findsOneWidget);
    expect(find.text('다가오는 구독 결제'), findsOneWidget);
  });

  testWidgets('HomeScreen renders empty state when store has no records', (
    tester,
  ) async {
    final store = TdayStore(clock: () => fixedNow, seed: false);
    await tester.pumpWidget(
      wrap(HomeScreen(store: store, clock: () => fixedNow)),
    );

    expect(find.text('오늘 기록이 아직 없습니다'), findsOneWidget);
  });
}
