import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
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

    expect(find.text('템플릿'), findsOneWidget);
    expect(find.textContaining('수집된 결제 알림'), findsOneWidget);
    expect(find.text('연결하기'), findsOneWidget);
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
    'Mobile 390x844 renders timeline-3 ruler, switches slot, and handles 1.3x text scale',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(clock: () => fixedNow);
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

      expect(find.text('07시'), findsOneWidget);
      expect(find.text('18시'), findsOneWidget);
      await tester.tap(find.text('18시'));
      await tester.pumpAndSettle();
      expect(find.text('18:00'), findsOneWidget);
    },
  );

  testWidgets(
    'TimelineScreen at 360x840 fits all 6 time slots inside viewport without clipping',
    (tester) async {
      const size = Size(360, 840);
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

      for (final slot in ['07시', '10시', '12시', '15시', '18시', '21시']) {
        final finder = find.text(slot);
        expect(finder, findsOneWidget);
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(360));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TimelineScreen header date opens DatePickerDialog and updates selected day',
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
      expect(find.byType(DatePickerDialog), findsOneWidget);

      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.textContaining('15일'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
