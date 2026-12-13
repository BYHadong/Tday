import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
import 'package:tday/features/insights/presentation/stats_screen.dart';

import 'helpers/tday_test_app.dart';

void main() {
  testWidgets('TdayApp renders mobile NavigationBar at 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/home'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('TdayApp renders desktop NavigationDrawer at 1440px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/stats'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDrawer), findsOneWidget);
    expect(find.text('오프라인 · 대기 큐 2건'), findsOneWidget);
    expect(find.byType(StatsScreen), findsOneWidget);
  });

  testWidgets('TdayApp supports ?state=empty query simulation', (tester) async {
    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/ledger?state=empty'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
  });
}
