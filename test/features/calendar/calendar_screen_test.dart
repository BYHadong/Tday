import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/app/tday_shell.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/google/google_sync_controller.dart';
import 'package:tday/features/calendar/presentation/calendar_screen.dart';
import 'package:tday/features/calendar/presentation/calendar_widgets.dart';
import 'package:tday/features/integrations/data/integration_settings.dart';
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

    await tester.scrollUntilVisible(
      find.byType(CalendarDetailPanel),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final detailScheduleTab = find.descendant(
      of: find.byType(CalendarDetailPanel),
      matching: find.text('예정'),
    );
    await tester.ensureVisible(detailScheduleTab);
    await tester.tap(detailScheduleTab);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(CalendarDetailPanel),
        matching: find.text('AI 초안'),
      ),
      findsOneWidget,
    );

    final detailHabitTab = find.descendant(
      of: find.byType(CalendarDetailPanel),
      matching: find.text('루틴'),
    );
    await tester.ensureVisible(detailHabitTab);
    await tester.tap(detailHabitTab);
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

  testWidgets(
    'CalendarScreen hides GoogleSyncBar when Google integrations are disabled',
    (tester) async {
      final store = TdayStore();
      await tester.pumpTday(
        store: store,
        _wrap(CalendarScreen(), size: const Size(1440, 900)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('calendar_profile_expand_trigger')),
        findsNothing,
      );
      expect(find.text('연동 선택'), findsNothing);
    },
  );

  testWidgets(
    'GoogleSyncBar expands all Google Calendar profiles inline and applies multi-selection on mobile and desktop',
    (tester) async {
      for (final size in const [Size(390, 844), Size(1440, 900)]) {
        await tester.binding.setSurfaceSize(size);
        final store = TdayStore();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tdayStoreSourceProvider.overrideWithValue(store),
              integrationSettingsProvider.overrideWith(
                () => _FixedCalIntegrationSettingsNotifier(
                  const IntegrationSettings(googleCalendarEnabled: true),
                ),
              ),
              googleSyncControllerProvider.overrideWith(
                () => _PreloadedCalSyncController(
                  const GoogleSyncState(
                    calendars: [
                      GoogleCalendarInfo(
                        id: 'byou0070@gmail.com',
                        summary: 'byou0070@gmail.com',
                        primary: true,
                      ),
                      GoogleCalendarInfo(id: 'family', summary: '가족'),
                      GoogleCalendarInfo(
                        id: 'holidays',
                        summary: '대한민국의 휴일',
                        accessRole: 'reader',
                      ),
                    ],
                  ),
                ),
              ),
            ],
            child: _wrap(CalendarScreen(), size: size),
          ),
        );
        await tester.pumpAndSettle();

        final trigger = find.byKey(
          const ValueKey('calendar_profile_expand_trigger'),
        );
        expect(trigger, findsOneWidget);
        await tester.ensureVisible(trigger);
        await tester.tap(trigger);
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            const ValueKey('calendar_profile_item_byou0070@gmail.com'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar_profile_item_family')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar_profile_item_holidays')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('calendar_profile_item_family')),
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar_profile_item_family')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('calendar_profile_apply_button')),
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar_profile_apply_button')),
        );
        await tester.pumpAndSettle();

        expect(store.selectedGoogleCalendarIds.contains('family'), isTrue);
      }
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Schedule tab hides past events, removes Switch, bundles recurring, groups birthdays, sorts, and renders profile colors',
    (tester) async {
      final fixedNow = DateTime(2026, 12, 22, 10, 0);
      for (final size in const [Size(390, 844), Size(1440, 900)]) {
        await tester.binding.setSurfaceSize(size);
        final store = TdayStore(seed: false)
          ..setSelectedGoogleCalendarIds({
            'primary_cal',
            'family_cal',
            'bday_cal',
          }, primaryCalendarId: 'primary_cal')
          ..upsertTodo(
            TodoSchedule(
              id: 'past_evt',
              title: '지난 일정',
              type: TodoType.schedule,
              dueAtUtc: DateTime(2026, 12, 20, 10, 0).toUtc(),
              endAtUtc: DateTime(2026, 12, 20, 11, 0).toUtc(),
              externalCalendarId: 'primary_cal',
            ),
          )
          ..upsertTodo(
            TodoSchedule(
              id: 'future_general',
              title: '치과 예약',
              type: TodoType.schedule,
              dueAtUtc: DateTime(2026, 12, 26, 14, 0).toUtc(),
              externalCalendarId: 'primary_cal',
            ),
          )
          ..upsertTodo(
            TodoSchedule(
              id: 'bday_kim',
              title: '김건 생일',
              type: TodoType.schedule,
              dueAtUtc: DateTime(2027, 5, 26, 8, 0).toUtc(),
              externalCalendarId: 'family_cal',
            ),
          )
          ..upsertTodo(
            TodoSchedule(
              id: 'bday_aqua',
              title: 'Minato Aqua',
              type: TodoType.schedule,
              dueAtUtc: DateTime(2026, 12, 28, 0, 0).toUtc(),
              isAllDay: true,
              externalSource: 'googleCalendar',
              externalCalendarId: 'bday_cal',
            ),
          );

        for (final dt in [
          DateTime(2026, 12, 31, 17, 0),
          DateTime(2027, 1, 31, 17, 0),
          DateTime(2027, 3, 31, 17, 0),
          DateTime(2027, 5, 31, 17, 0),
        ]) {
          store.upsertTodo(
            TodoSchedule(
              id: 'bera_${dt.year}_${dt.month}',
              title: '베라',
              type: TodoType.schedule,
              dueAtUtc: dt.toUtc(),
              externalCalendarId: 'primary_cal',
              externalId:
                  'master_bera_${dt.year}${dt.month.toString().padLeft(2, '0')}31',
            ),
          );
        }

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tdayStoreSourceProvider.overrideWithValue(store),
              integrationSettingsProvider.overrideWith(
                () => _FixedCalIntegrationSettingsNotifier(
                  const IntegrationSettings(googleCalendarEnabled: true),
                ),
              ),
              googleSyncControllerProvider.overrideWith(
                () => _PreloadedCalSyncController(
                  const GoogleSyncState(
                    calendars: [
                      GoogleCalendarInfo(
                        id: 'primary_cal',
                        summary: '내 캘린더',
                        primary: true,
                      ),
                      GoogleCalendarInfo(id: 'family_cal', summary: '가족'),
                      GoogleCalendarInfo(
                        id: 'bday_cal',
                        summary: 'Hololive Birthdays',
                      ),
                    ],
                  ),
                ),
              ),
            ],
            child: _wrap(CalendarScreen(clock: () => fixedNow), size: size),
          ),
        );
        await tester.pumpAndSettle();

        // Legend shows profile names
        expect(find.text('내 캘린더'), findsWidgets);
        expect(find.text('가족'), findsWidgets);
        expect(find.text('Hololive Birthdays'), findsWidgets);

        // Switch to 예정 tab
        await tester.scrollUntilVisible(
          find.byType(CalendarDetailPanel),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final detailScheduleTab = find.descendant(
          of: find.byType(CalendarDetailPanel),
          matching: find.text('예정'),
        );
        await tester.ensureVisible(detailScheduleTab);
        await tester.tap(detailScheduleTab);
        await tester.pumpAndSettle();

        // No Switch widgets in 예정 tab
        expect(find.byType(Switch), findsNothing);
        // Past schedule is hidden in the 예정 detail panel (still visible on calendar grid)
        expect(
          find.descendant(
            of: find.byType(CalendarDetailPanel),
            matching: find.text('지난 일정'),
          ),
          findsNothing,
        );
        // Categories & bundled recurring series
        expect(find.text('일반 예정'), findsOneWidget);
        expect(find.text('매월 · 정기 반복'), findsOneWidget);
        expect(find.text('생일'), findsOneWidget);
        expect(find.text('4회'), findsOneWidget);
        expect(find.text('+3건'), findsOneWidget);
        expect(find.text('김건 생일'), findsOneWidget);
        expect(find.text('Minato Aqua'), findsWidgets);

        // Sort button exists
        expect(
          find.byKey(const ValueKey('schedule_sort_button')),
          findsOneWidget,
        );
      }
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'SCR-006A Todo panel renders individual cards with 일과 전환 on active todos and 완료됨 on completed todos',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(seed: false)
        ..upsertTodo(
          TodoSchedule(
            id: 'todo_active',
            title: '물프 발표 슬라이드 최종 점검',
            type: TodoType.todo,
            dueAtUtc: DateTime(2026, 12, 22, 14, 0).toUtc(),
            isCompleted: false,
          ),
        )
        ..upsertTodo(
          TodoSchedule(
            id: 'todo_done',
            title: '팀 회의록 노션 공유 완료',
            type: TodoType.todo,
            dueAtUtc: DateTime(2026, 12, 22, 10, 20).toUtc(),
            isCompleted: true,
          ),
        );

      await tester.pumpTday(
        store: store,
        _wrap(CalendarScreen(), size: const Size(1440, 900)),
      );
      await tester.pumpAndSettle();

      expect(find.text('물프 발표 슬라이드 최종 점검'), findsWidgets);
      expect(find.text('팀 회의록 노션 공유 완료'), findsWidgets);
      expect(find.text('일과 전환'), findsOneWidget);
      expect(find.text('완료됨'), findsOneWidget);
      expect(find.text('일정 · 루틴 작성'), findsOneWidget);
    },
  );

  testWidgets(
    'Desktop TdayShell SCR-006A renders top bar month/profile selector, clean grid without duplicate header, and pill tabs',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final store = TdayStore(seed: true)
        ..setSelectedGoogleCalendarIds({
          'primary',
          'holidays',
        }, primaryCalendarId: 'primary')
        ..upsertTodo(
          TodoSchedule(
            id: 'todo_1',
            title: '물프 발표 슬라이드 최종 점검',
            type: TodoType.todo,
            dueAtUtc: DateTime(2026, 12, 22, 14, 0).toUtc(),
            isCompleted: false,
          ),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(store),
            integrationSettingsProvider.overrideWith(
              () => _FixedCalIntegrationSettingsNotifier(
                const IntegrationSettings(googleCalendarEnabled: true),
              ),
            ),
            googleSyncControllerProvider.overrideWith(
              () => _PreloadedCalSyncController(
                const GoogleSyncState(
                  calendars: [
                    GoogleCalendarInfo(
                      id: 'primary',
                      summary: 'byou0070@gmail.com',
                      primary: true,
                    ),
                    GoogleCalendarInfo(id: 'holidays', summary: '대한민국의 휴일'),
                  ],
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: TdayShell(
              location: TdayRoute.calendar,
              child: const CalendarScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Top bar has month + profile selector, and no duplicate inner '일정·루틴 작성' button.
      expect(find.textContaining('전체 프로필'), findsOneWidget);
      expect(find.text('일정·루틴 작성'), findsNothing);
      expect(find.text('일정 · 루틴 작성'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(CalendarDetailPanel),
          matching: find.text('할 일'),
        ),
        findsOneWidget,
      );

      // Profile selector floats over CalendarMonthGrid without shifting it down.
      final gridTopBefore = tester
          .getTopLeft(find.byType(CalendarMonthGrid))
          .dy;
      expect(
        find.byKey(const ValueKey('calendar_profile_apply_button')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey('desktop_calendar_profile_trigger')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(CalendarMonthGrid)).dy,
        gridTopBefore,
      );
      expect(
        find.byKey(const ValueKey('calendar_profile_apply_button')),
        findsOneWidget,
      );

      // Selected date schedule card is rendered below the calendar.
      expect(
        find.byKey(const ValueKey('calendar_selected_date_list')),
        findsOneWidget,
      );

      // Existing selected profile must be pre-checked in the draft checklist.
      final primaryCheckbox = tester.widget<Checkbox>(
        find.descendant(
          of: find.byKey(const ValueKey('calendar_profile_item_primary')),
          matching: find.byType(Checkbox),
        ),
      );
      expect(primaryCheckbox.value, isTrue);

      // Collapsing via GoogleSyncBar header also closes top-bar dropdown state.
      await tester.tap(
        find.byKey(const ValueKey('calendar_profile_expand_trigger')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('calendar_profile_apply_button')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'CalendarMonthGrid caps each day cell to 2 pills with uniform row height and updates SelectedDateScheduleCard on tap',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fixedNow = DateTime(2026, 12, 22, 10, 0);
      final store = TdayStore(seed: false);
      for (var i = 1; i <= 4; i++) {
        store.upsertTodo(
          TodoSchedule(
            id: 'multi_evt_$i',
            title: '겹침 일정 $i',
            type: TodoType.schedule,
            dueAtUtc: DateTime(2026, 12, 22, 8 + i, 0).toUtc(),
          ),
        );
      }
      store.upsertTodo(
        TodoSchedule(
          id: 'single_evt_23',
          title: '23일 단독 일정',
          type: TodoType.schedule,
          dueAtUtc: DateTime(2026, 12, 23, 14, 0).toUtc(),
        ),
      );

      await tester.pumpTday(
        store: store,
        _wrap(
          CalendarScreen(clock: () => fixedNow),
          size: const Size(1440, 900),
        ),
      );
      await tester.pumpAndSettle();

      // Max 2 pills in cell + '+2개' badge in header.
      expect(find.text('+2개'), findsOneWidget);
      final listFinder = find.byKey(
        const ValueKey('calendar_selected_date_list'),
      );
      expect(listFinder, findsOneWidget);
      expect(
        find.descendant(of: listFinder, matching: find.text('겹침 일정 1')),
        findsOneWidget,
      );

      // Tap day 23 -> SelectedDateScheduleCard updates to show day 23's event.
      await tester.tap(find.text('23').first);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: listFinder, matching: find.text('23일 단독 일정')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Desktop TdayShell SCR-006A shows fallback prompt when Google is disabled and renders cleanly at 1024px dark 1.3x scale',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = TdayStore(seed: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(store),
            integrationSettingsProvider.overrideWith(
              () => _FixedCalIntegrationSettingsNotifier(
                const IntegrationSettings(googleCalendarEnabled: false),
              ),
            ),
            googleSyncControllerProvider.overrideWith(
              () => _PreloadedCalSyncController(const GoogleSyncState()),
            ),
          ],
          child: MaterialApp(
            theme: TdayTheme.dark,
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: TdayShell(
                  location: TdayRoute.calendar,
                  child: const CalendarScreen(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationDrawer), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('desktop_calendar_profile_trigger')),
      );
      await tester.pumpAndSettle();
      expect(find.text('계정 연동'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _FixedCalIntegrationSettingsNotifier extends IntegrationSettingsNotifier {
  _FixedCalIntegrationSettingsNotifier(this._initial);
  final IntegrationSettings _initial;

  @override
  IntegrationSettings build() => _initial;
}

class _PreloadedCalSyncController extends GoogleSyncController {
  _PreloadedCalSyncController(this._initial);
  final GoogleSyncState _initial;

  @override
  GoogleSyncState build() => _initial;

  @override
  Future<void> syncAll({bool? calendarEnabled, bool? tasksEnabled}) async {}
}
