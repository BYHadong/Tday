import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/calendar/presentation/upcoming_todo_bundler.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

void main() {
  test('bundles recurring schedules, hides past events, and groups distant birthdays', () {
    final now = DateTime(2026, 12, 22, 10, 0);
    final todos = <TodoSchedule>[
      TodoSchedule(
        id: 'past_evt',
        title: '지난 일정',
        type: TodoType.schedule,
        dueAtUtc: DateTime(2026, 12, 20, 10, 0).toUtc(),
        endAtUtc: DateTime(2026, 12, 20, 11, 0).toUtc(),
      ),
      for (final dt in [
        DateTime(2026, 12, 31, 17, 0),
        DateTime(2027, 1, 31, 17, 0),
        DateTime(2027, 3, 31, 17, 0),
        DateTime(2027, 5, 31, 17, 0),
      ])
        TodoSchedule(
          id: 'bera_${dt.year}_${dt.month}',
          title: '베라',
          type: TodoType.schedule,
          dueAtUtc: dt.toUtc(),
          externalId:
              'master_bera_${dt.year}${dt.month.toString().padLeft(2, '0')}31',
        ),
      TodoSchedule(
        id: 'bday_1',
        title: '김건 생일',
        type: TodoType.schedule,
        dueAtUtc: DateTime(2027, 5, 26, 8, 0).toUtc(),
      ),
      TodoSchedule(
        id: 'bday_2',
        title: '이영희 생일',
        type: TodoType.schedule,
        dueAtUtc: DateTime(2027, 6, 10, 8, 0).toUtc(),
      ),
      TodoSchedule(
        id: 'bday_3',
        title: '박민수 생신',
        type: TodoType.schedule,
        dueAtUtc: DateTime(2027, 7, 1, 8, 0).toUtc(),
      ),
      TodoSchedule(
        id: 'todo_1',
        title: '발표 슬라이드 점검',
        type: TodoType.todo,
        dueAtUtc: DateTime(2026, 12, 22, 14, 0).toUtc(),
      ),
    ];

    final summary = buildUpcomingHomeBundles(allTodos: todos, nowLocal: now);

    expect(summary.entries.any((e) => e.title == '지난 일정'), isFalse);

    final bera = summary.entries.where((e) => e.title == '베라').toList();
    expect(bera, hasLength(1));
    expect(bera.first.badgeText, '매월 · 4회');
    expect(bera.first.showCheckbox, isFalse);

    final bdayCluster = summary.entries
        .where((e) => e.keyword == UpcomingKeywordCategory.birthday)
        .toList();
    expect(bdayCluster, hasLength(1));
    expect(bdayCluster.first.badgeText, '생일 3건');
    expect(bdayCluster.first.showCheckbox, isFalse);

    final todo = summary.entries.first;
    expect(todo.title, '발표 슬라이드 점검');
    expect(todo.keyword, UpcomingKeywordCategory.academic);
    expect(todo.showCheckbox, isTrue);
  });

  testWidgets(
    'HomeScreen renders Checkbox only for TodoType.todo and not schedules',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime(2026, 12, 22, 10, 0);
      final store = TdayStore(seed: false, clock: () => now)
        ..upsertTodo(
          TodoSchedule(
            id: 't1',
            title: '할일 항목',
            type: TodoType.todo,
            dueAtUtc: DateTime(2026, 12, 22, 14, 0).toUtc(),
          ),
        )
        ..upsertTodo(
          TodoSchedule(
            id: 's1',
            title: '베라',
            type: TodoType.schedule,
            dueAtUtc: DateTime(2026, 12, 31, 17, 0).toUtc(),
          ),
        )
        ..upsertTodo(
          TodoSchedule(
            id: 's2',
            title: '베라',
            type: TodoType.schedule,
            dueAtUtc: DateTime(2027, 1, 31, 17, 0).toUtc(),
          ),
        );

      await tester.pumpTday(
        store: store,
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(body: HomeScreen(clock: () => now)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('할일 항목'), findsOneWidget);
      expect(find.text('베라'), findsOneWidget);
      expect(find.text('매월 · 2회'), findsOneWidget);
      // Only 1 Checkbox (for '할일 항목'), zero for '베라' schedule.
      expect(find.byType(Checkbox), findsOneWidget);
    },
  );
}
