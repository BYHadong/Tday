import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/widgets/tday_badges.dart';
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
    final expectedLabel = formatPcSyncStatusLabel(
      isConnected: false,
      pendingCount: 2,
      isDesktopHub:
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.macOS ||
              defaultTargetPlatform == TargetPlatform.linux),
    );
    expect(
      find.descendant(
        of: find.byType(NavigationDrawer),
        matching: find.text(expectedLabel),
      ),
      findsOneWidget,
    );
    expect(find.byType(StatsScreen), findsOneWidget);
  });

  testWidgets('TdayApp supports ?state=empty query simulation', (tester) async {
    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/ledger?state=empty'));
    await tester.pumpAndSettle();
    expect(find.text('✦ 첫 기록 준비 완료'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome), findsWidgets);
  });

  testWidgets('TdayApp on #/search at 390x844 has no selected bottom tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(tdayRoutedApp(deepLink: '#/search'));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
    final homeSemantics = tester.getSemantics(find.text('홈'));
    expect(homeSemantics.flagsCollection.isSelected, isNot(Tristate.isTrue));
  });

  testWidgets(
    'TdayApp on #/export at 1440x900 selects 통계 in NavigationDrawer',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(tdayRoutedApp(deepLink: '#/export'));
      await tester.pumpAndSettle();

      final drawer = tester.widget<NavigationDrawer>(
        find.byType(NavigationDrawer),
      );
      expect(drawer.selectedIndex, 4);
    },
  );

  testWidgets(
    'Fold 768x900 respects bottom taskbar viewPadding and systemGestureInsets without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(768, 900);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.systemGestureInsets = const FakeViewPadding(bottom: 64);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(tdayRoutedApp(deepLink: '#/calendar'));
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      final railBox = tester.getRect(find.byType(NavigationRail));
      expect(railBox.bottom, lessThanOrEqualTo(900 - 48));
      expect(tester.takeException(), isNull);
    },
  );
}
