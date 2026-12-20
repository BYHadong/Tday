import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/calendar/presentation/calendar_screen.dart';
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
  testWidgets('CalendarScreen renders narrow 390x844 and switches tabs', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore();
    await tester.pumpTday(
      store: store,
      _wrap(CalendarScreen(), size: const Size(390, 844)),
    );

    expect(find.text('할일'), findsWidgets);
    expect(find.text('예정'), findsWidgets);
    expect(find.text('루틴'), findsOneWidget);

    await tester.tap(find.text('예정').last);
    await tester.pumpAndSettle();
    expect(find.text('AI 초안'), findsOneWidget);

    await tester.tap(find.text('루틴'));
    await tester.pumpAndSettle();
    expect(find.textContaining('연속'), findsWidgets);
  });

  testWidgets('CalendarScreen renders wide 1440x900 7:3 split', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore();
    await tester.pumpTday(
      store: store,
      _wrap(CalendarScreen(), size: const Size(1440, 900)),
    );

    expect(find.text('루틴 달성'), findsOneWidget);
    expect(find.text('지출'), findsWidgets);
  });

  testWidgets('CalendarScreen renders empty state when UiStateMode.empty', (
    tester,
  ) async {
    final store = TdayStore();
    await tester.pumpTday(
      store: store,
      mode: UiStateMode.empty,
      _wrap(CalendarScreen()),
    );

    expect(find.text('캘린더 일정이 없습니다'), findsOneWidget);
  });

  testWidgets('adds Todo and Habit without controller disposal crash', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = TdayStore();

    await tester.pumpTday(
      store: store,
      _wrap(CalendarScreen(), size: const Size(1280, 900)),
    );
    await tester.pumpAndSettle();

    // Open add dialog and add a Todo
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '제목'), '테스트 할일');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(store.todos.any((t) => t.title == '테스트 할일'), isTrue);

    // Open add dialog again and add a Habit (루틴)
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('루틴').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '제목'), '물 마시기');
    await tester.enterText(
      find.widgetWithText(TextField, '목표 단위 (예: 2L, 30분)'),
      '2L',
    );
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(
      store.todos.any((t) => t.title == '물 마시기' && t.type == TodoType.habit),
      isTrue,
    );
  });

  testWidgets('renders calendar cell item chips and larger day typography', (
    tester,
  ) async {
    final fixedNow = DateTime(2026, 12, 15, 10, 0);
    final store = TdayStore()
      ..upsertTodo(
        TodoSchedule(
          id: 'cal_chip_todo',
          title: '셀 할일 테스트',
          type: TodoType.todo,
          dueAtUtc: DateTime(2026, 12, 15, 14, 0).toUtc(),
          isCompleted: false,
        ),
      );

    // Desktop 1440x900 -> 20px day number + cell pill + header CTA
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpTday(
      store: store,
      _wrap(CalendarScreen(clock: () => fixedNow), size: const Size(1440, 900)),
    );
    expect(find.text('셀 할일 테스트'), findsWidgets);
    expect(find.text('일정·루틴 작성'), findsOneWidget);
    final day15Desktop = tester.widget<Text>(find.text('15').first);
    expect(day15Desktop.style?.fontSize, 20);

    // Mobile 390x844 -> 17px day number
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpTday(
      store: store,
      _wrap(CalendarScreen(clock: () => fixedNow), size: const Size(390, 844)),
    );
    final day15Mobile = tester.widget<Text>(find.text('15').first);
    expect(day15Mobile.style?.fontSize, 17);
  });
}
