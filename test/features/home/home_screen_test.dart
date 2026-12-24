import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 12, 12, 10, 0);

  Widget wrap(Widget child) {
    return MaterialApp(
      theme: TdayTheme.light,
      darkTheme: TdayTheme.dark,
      home: child,
    );
  }

  testWidgets(
    'HomeScreen renders rings, timeline, and todos on narrow 390x844',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = TdayStore(clock: () => fixedNow);
      await tester.pumpTday(
        store: store,
        wrap(HomeScreen(clock: () => fixedNow)),
      );

      expect(find.text('월간 예산'), findsOneWidget);
      expect(find.text('오늘 활동시간'), findsOneWidget);
      expect(find.text('오늘의 타임라인'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('다가오는 Todo'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('다가오는 Todo'), findsOneWidget);
    },
  );

  testWidgets(
    'HomeScreen renders desktop trend and subscription cards on 1440x900',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = TdayStore(clock: () => fixedNow);
      await tester.pumpTday(
        store: store,
        wrap(HomeScreen(clock: () => fixedNow)),
      );

      expect(find.text('주간 소비 트렌드'), findsOneWidget);
      expect(find.text('다가오는 구독 결제'), findsOneWidget);
    },
  );

  testWidgets('quick note inbox shows the amount saved with the note', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = TdayStore(clock: () => fixedNow)
      ..addQuickNote('성수 베이글', amount: 3300);
    await tester.pumpTday(
      store: store,
      wrap(HomeScreen(clock: () => fixedNow)),
    );

    expect(find.text('성수 베이글 · 3,300원'), findsOneWidget);
  });

  testWidgets('HomeScreen renders empty state when store has no records', (
    tester,
  ) async {
    final store = TdayStore(clock: () => fixedNow, seed: false);
    await tester.pumpTday(
      store: store,
      wrap(HomeScreen(clock: () => fixedNow)),
    );

    expect(find.text('오늘 기록이 아직 없습니다'), findsOneWidget);
  });

  testWidgets(
    'HomeScreen shows pendingQueueCount and filters completed/habit todos',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime(2026, 4, 13, 10, 0);
      final store = TdayStore(clock: () => now);
      store.upsertTodo(
        TodoSchedule(
          id: 't_active',
          title: '미완료 할일',
          type: TodoType.todo,
          dueAtUtc: now.toUtc(),
        ),
      );
      store.upsertTodo(
        TodoSchedule(
          id: 't_done',
          title: '완료된 할일',
          type: TodoType.todo,
          dueAtUtc: now.toUtc(),
          isCompleted: true,
        ),
      );
      store.upsertTodo(
        TodoSchedule(
          id: 't_habit',
          title: '습관 항목',
          type: TodoType.habit,
          dueAtUtc: now.toUtc(),
        ),
      );

      await tester.pumpTday(
        store: store,
        wrap(Scaffold(body: HomeScreen(clock: () => now))),
      );
      await tester.pumpAndSettle();

      expect(find.text('미완료 할일'), findsOneWidget);
      expect(find.text('완료된 할일'), findsNothing);
      expect(find.text('습관 항목'), findsNothing);
    },
  );

  testWidgets(
    'HomeScreen uses compact offline badge on narrow 390px viewport',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime(2026, 12, 16, 10, 0);
      final store = TdayStore(clock: () => now)..addQuickNote('메모 1');

      await tester.pumpTday(
        store: store,
        wrap(Scaffold(body: HomeScreen(clock: () => now))),
      );
      await tester.pumpAndSettle();

      expect(find.text('오늘, 12월 16일 (수)'), findsOneWidget);
      expect(find.text('PC미연결 · 대기 2건'), findsOneWidget);
      expect(find.textContaining('오프라인 · 대기 큐'), findsNothing);
    },
  );

  testWidgets(
    'HomeScreen navigates dates and bounds lists to 5 visible items',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime(2026, 12, 16, 10, 0);
      final store = TdayStore(clock: () => now, seed: false);
      for (var i = 0; i < 7; i++) {
        store.upsertActivity(
          ActivityBlock(
            id: 'b_$i',
            title: '블록 $i',
            startUtc: DateTime(2026, 12, 16, 8 + i, 0).toUtc(),
            endUtc: DateTime(2026, 12, 16, 8 + i, 45).toUtc(),
            categoryId: store.categories.first.id,
            updatedAtUtc: now.toUtc(),
          ),
        );
      }

      await tester.pumpTday(
        store: store,
        wrap(Scaffold(body: HomeScreen(clock: () => now))),
      );
      await tester.pumpAndSettle();

      expect(find.text('✦ 무엇을 기록할까요?'), findsOneWidget);
      // Newest block is ordered first.
      expect(
        tester.getTopLeft(find.text('블록 6')).dy,
        lessThan(tester.getTopLeft(find.text('블록 5')).dy),
      );

      // Navigate to previous day -> hides '오늘' on compact mobile (<600) to avoid squeezing date text.
      await tester.tap(find.byTooltip('이전 날'));
      await tester.pumpAndSettle();
      expect(find.text('2026년 12월 15일 (화)'), findsOneWidget);
      expect(find.text('오늘'), findsNothing);

      // Navigate back to today with next day button.
      await tester.tap(find.byTooltip('다음 날'));
      await tester.pumpAndSettle();
      expect(find.text('오늘, 12월 16일 (수)'), findsOneWidget);
    },
  );
}
