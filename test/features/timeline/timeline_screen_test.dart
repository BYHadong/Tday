import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/widgets/widgets.dart';
import 'package:tday/features/timeline/presentation/block_editor_modal.dart';
import 'package:tday/features/timeline/presentation/timeline_screen.dart';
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

  testWidgets('TimelineScreen renders mobile tray bar on narrow 390x844', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = TdayStore(clock: () => fixedNow);
    await tester.pumpTday(
      store: store,
      wrap(TimelineScreen(clock: () => fixedNow)),
    );

    expect(
      find.byKey(const ValueKey('timeline_sort_toggle_mobile')),
      findsOneWidget,
    );
    expect(find.text('템플릿'), findsNothing);
    expect(find.textContaining('수집된 결제 알림'), findsOneWidget);
    expect(find.text('연결하기'), findsOneWidget);
  });

  testWidgets('BlockEditorModal switches to 루틴 tab and saves RoutineTemplate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = TdayStore(clock: () => fixedNow);
    final initialCount = store.routineTemplates.length;

    await tester.pumpTday(
      store: store,
      wrap(
        Scaffold(
          body: BlockEditorModal(
            store: store,
            clock: () => fixedNow,
            selectedDayStart: DateTime(2026, 12, 12),
            existing: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('루틴'));
    await tester.pumpAndSettle();

    expect(find.text('새 루틴 추가'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, '활동 내용'),
      '저녁 스트레칭 30분',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('루틴 저장'));
    await tester.pumpAndSettle();

    expect(store.routineTemplates.length, initialCount + 1);
    final saved = store.routineTemplates.last;
    expect(saved.title, '저녁 스트레칭 30분');
    expect(saved.startDateLocal, DateTime(2026, 12, 12));
    expect(saved.endDateLocal, isNotNull);
    expect(saved.weekdays, isNotEmpty);
  });

  testWidgets(
    'TimelineScreen renders side notification tray on wide 1440x900',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = TdayStore(clock: () => fixedNow);
      await tester.pumpTday(
        store: store,
        wrap(TimelineScreen(clock: () => fixedNow)),
      );

      expect(find.text('수동 지출 추가'), findsOneWidget);
      expect(find.textContaining('수집된 결제 알림'), findsOneWidget);
    },
  );

  testWidgets('TimelineScreen renders empty state when day has no blocks', (
    tester,
  ) async {
    final store = TdayStore(clock: () => fixedNow, seed: false);
    await tester.pumpTday(
      store: store,
      wrap(TimelineScreen(clock: () => fixedNow)),
    );

    expect(find.text('이 날의 일과가 없습니다'), findsOneWidget);
  });

  testWidgets(
    'Timeline shows local midnight display, overlap pill, and delete confirmation with undo',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime(2026, 4, 13, 10, 0);
      final store = TdayStore(clock: () => now);
      final catId = store.categories.first.id;
      // Add a block crossing local midnight
      store.upsertActivity(
        ActivityBlock(
          id: 'midnight_1',
          title: '야간 작업',
          startUtc: DateTime(2026, 4, 13, 23, 0).toUtc(),
          endUtc: DateTime(2026, 4, 14, 1, 0).toUtc(),
          categoryId: catId,
          updatedAtUtc: now.toUtc(),
        ),
      );
      // Add an overlapping block
      store.upsertActivity(
        ActivityBlock(
          id: 'overlap_1',
          title: '겹치는 작업',
          startUtc: DateTime(2026, 4, 13, 23, 30).toUtc(),
          endUtc: DateTime(2026, 4, 14, 0, 30).toUtc(),
          categoryId: catId,
          updatedAtUtc: now.toUtc(),
        ),
      );

      await tester.pumpTday(
        store: store,
        wrap(Scaffold(body: TimelineScreen(clock: () => now))),
      );
      await tester.pumpAndSettle();

      expect(find.text('익일 연결'), findsWidgets);
      expect(find.text('시간 겹침'), findsWidgets);

      // Tap '야간 작업' to open editor, verify category dropdown, and delete with undo
      await tester.tap(find.text('야간 작업'));
      await tester.pumpAndSettle();
      expect(find.text('카테고리'), findsOneWidget);

      await tester.tap(find.byTooltip('일과 삭제'));
      await tester.pumpAndSettle();
      expect(find.text('일과 삭제'), findsOneWidget);
      expect(find.text('이 일과를 삭제할까요?'), findsOneWidget);

      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      expect(store.activities.any((a) => a.id == 'midnight_1'), isFalse);
      expect(find.text('되돌리기'), findsOneWidget);

      await tester.tap(find.text('되돌리기'));
      await tester.pumpAndSettle();
      expect(store.activities.any((a) => a.id == 'midnight_1'), isTrue);
    },
  );

  testWidgets(
    'Desktop 1440x900 renders timeline-2 4-column spine and Quick Authoring Hub',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(clock: () => fixedNow);
      await tester.pumpTday(
        store: store,
        wrap(TimelineScreen(clock: () => fixedNow)),
      );
      await tester.pumpAndSettle();

      expect(find.text('오전'), findsOneWidget);
      expect(find.text('오후'), findsOneWidget);
      expect(find.text('저녁'), findsOneWidget);
      expect(find.text('야간'), findsOneWidget);
      expect(find.text('빠른 카드 작성'), findsOneWidget);
    },
  );

  testWidgets(
    'TimelineScreen hides MobileTimeline3Card and hides mobile tray when unlinked is empty',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(clock: () => fixedNow, seed: false);
      await tester.pumpTday(
        store: store,
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            textScaler: TextScaler.linear(1.3),
          ),
          child: wrap(TimelineScreen(clock: () => fixedNow)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('오늘의 하루, 시간의 흐름대로.'), findsNothing);
      expect(find.textContaining('수집된 결제 알림'), findsNothing);
    },
  );

  testWidgets(
    'TimelineScreen header date opens TdayDatePickerDialog and updates selected day',
    (tester) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(clock: () => fixedNow);
      await tester.pumpTday(
        store: store,
        wrap(TimelineScreen(clock: () => fixedNow)),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('timeline_header_date_picker_button')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TdayDatePickerDialog), findsOneWidget);

      await tester.tap(find.text('15').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('완료'));
      await tester.pumpAndSettle();

      expect(find.textContaining('15일'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
