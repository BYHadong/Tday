import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/app/tday_shell.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/widgets/widgets.dart';
import 'package:tday/core/platform/google/google_sync_controller.dart';
import 'package:tday/core/platform/oauth/oauth_session.dart';
import 'package:tday/features/calendar/presentation/calendar_screen.dart';
import 'package:tday/features/calendar/presentation/calendar_widgets.dart';
import 'package:tday/features/integrations/data/integration_settings.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/fake_oauth_session.dart';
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

    final bundleBtn = find.byKey(
      const ValueKey('mobile_calendar_bundle_button'),
    );
    expect(bundleBtn, findsOneWidget);
    await tester.tap(bundleBtn);
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDetailPanel), findsOneWidget);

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
    'Mobile hides GoogleSyncBar, shows 오늘 and 프로필 3/3 above calendar without chevrons, and opens DatePicker + swipe',
    (tester) async {
      const size = Size(390, 844);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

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
          child: _wrap(
            CalendarScreen(clock: () => DateTime.utc(2026, 12, 23)),
            size: size,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // GoogleSyncBar is removed from mobile/fold calendar.
      expect(
        find.byKey(const ValueKey('calendar_profile_expand_trigger')),
        findsNothing,
      );

      // 오늘 and 프로필 3/3 sit above the calendar card; no < > chevrons on mobile.
      final todayBtn = find.byKey(
        const ValueKey('mobile_calendar_today_button'),
      );
      final profileBtn = find.byKey(
        const ValueKey('mobile_calendar_profile_button'),
      );
      expect(todayBtn, findsOneWidget);
      expect(profileBtn, findsOneWidget);
      expect(find.text('프로필 3/3'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);

      final headerPicker = find.byKey(
        const ValueKey('calendar_header_month_picker_button'),
      );
      expect(
        tester.getTopLeft(profileBtn).dy,
        lessThan(tester.getTopLeft(headerPicker).dy),
      );

      // Horizontal swipe on calendar grid navigates to next month.
      await tester.drag(find.byType(CalendarMonthGrid), const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.text('2027년 1월'), findsOneWidget);

      // Tapping month header opens TdayDatePickerDialog.
      await tester.tap(headerPicker);
      await tester.pumpAndSettle();
      expect(find.byType(TdayDatePickerDialog), findsOneWidget);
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

        // Switch to 예정 tab (on mobile <1024, open '일정 몰아 보기' sheet first)
        if (size.width < 1024) {
          await tester.tap(
            find.byKey(const ValueKey('mobile_calendar_bundle_button')),
          );
          await tester.pumpAndSettle();
        } else {
          await tester.ensureVisible(find.byType(CalendarDetailPanel));
          await tester.pumpAndSettle();
        }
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
        // No inline category ChoiceChips in 예정 tab; grouped by profile instead.
        expect(
          find.descendant(
            of: find.byType(CalendarDetailPanel),
            matching: find.byType(ChoiceChip),
          ),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('schedule_profile_section_primary_cal')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('schedule_profile_section_family_cal')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('schedule_profile_section_bday_cal')),
          findsOneWidget,
        );
        expect(find.text('4회'), findsOneWidget);
        expect(find.text('+3건'), findsOneWidget);
        expect(find.text('김건 생일'), findsOneWidget);
        expect(find.text('Minato Aqua'), findsWidgets);

        // Filter & sort dialog button exists and opens detailed filter dialog.
        final filterBtn = find.byKey(
          const ValueKey('schedule_filter_dialog_button'),
        );
        expect(filterBtn, findsOneWidget);
        await tester.ensureVisible(filterBtn);
        await tester.tap(filterBtn);
        await tester.pumpAndSettle();
        expect(find.text('예정 상세 필터 · 정렬'), findsOneWidget);

        // Filter to family_cal only (uncheck primary_cal & bday_cal) and sort by titleAsc.
        final primaryFilterFinder = find.byKey(
          const ValueKey('schedule_filter_profile_primary_cal'),
        );
        await tester.ensureVisible(primaryFilterFinder);
        await tester.tap(primaryFilterFinder);
        final bdayFilterFinder = find.byKey(
          const ValueKey('schedule_filter_profile_bday_cal'),
        );
        await tester.ensureVisible(bdayFilterFinder);
        await tester.tap(bdayFilterFinder);
        final sortTitleFinder = find.byKey(
          const ValueKey('schedule_filter_sort_titleAsc'),
        );
        await tester.ensureVisible(sortTitleFinder);
        await tester.tap(sortTitleFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('적용 ('));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('schedule_profile_section_family_cal')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('schedule_profile_section_primary_cal')),
          findsNothing,
        );

        // Inline reset restores all profiles.
        await tester.tap(
          find.byKey(const ValueKey('schedule_filter_inline_reset_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('schedule_profile_section_primary_cal')),
          findsOneWidget,
        );
        if (size.width < 1024) {
          Navigator.of(tester.element(find.byType(CalendarDetailPanel))).pop();
          await tester.pumpAndSettle();
        }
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

  testWidgets(
    'MobileCalendarProfileSheet edits alias and toggles profile visibility non-destructively at 390x844 and 768x900',
    (tester) async {
      for (final size in const [Size(390, 844), Size(768, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final store = TdayStore(seed: false);
        const calId = 'lk274r70uroesej7p8a4@group.calendar.google.com';
        store.upsertKnownGoogleCalendar(
          const GoogleCalendarInfo(
            id: calId,
            summary: calId,
            backgroundColor: '#0F9D58',
          ),
        );
        store.setSelectedGoogleCalendarIds(const {calId});
        store.upsertTodo(
          TodoSchedule(
            id: 'todo_profile_1',
            title: '프로필 테스트 일정',
            type: TodoType.schedule,
            dueAtUtc: DateTime.now().toUtc(),
            endAtUtc: DateTime.now().toUtc().add(const Duration(hours: 1)),
            externalCalendarId: calId,
          ),
        );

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
              theme: TdayTheme.light,
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(size: size),
                  child: const CalendarScreen(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('프로필 테스트 일정'), findsWidgets);

        await tester.tap(
          find.byKey(const Key('mobile_calendar_profile_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('캘린더 프로필 설정'), findsOneWidget);

        // Edit alias -> updates legend/badge to friendly alias.
        await tester.tap(find.byIcon(Icons.edit_outlined).first);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '오시 일정');
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();
        expect(
          store.knownGoogleCalendars.firstWhere((c) => c.id == calId).summary,
          '오시 일정',
        );

        // Toggle visibility off -> hides event without deleting it.
        await tester.tap(find.byType(Checkbox).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('선택 프로필 적용'));
        await tester.pumpAndSettle();

        expect(store.todos.any((t) => t.id == 'todo_profile_1'), isTrue);
        expect(store.isCalendarProfileVisible(calId), isFalse);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Fold cover 360x840 renders all 2-digit day numbers cleanly at 1.3x text scale',
    (tester) async {
      const size = Size(360, 840);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(seed: false);
      await tester.pumpTday(
        store: store,
        MediaQuery(
          data: const MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(1.3),
          ),
          child: _wrap(
            CalendarScreen(clock: () => DateTime.utc(2026, 12, 23)),
            size: size,
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final day in ['10', '15', '23', '28', '31']) {
        final finder = find.text(day);
        expect(finder, findsWidgets);
        final rect = tester.getRect(finder.first);
        expect(rect.width, greaterThan(0));
        expect(rect.height, greaterThan(0));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CalendarScreen prompts Google re-login banner when enabled without local session and clears it on login',
    (tester) async {
      const size = Size(390, 844);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeOAuth = FakeOAuthSession(provider: OAuthProviderId.google);
      final store = TdayStore(seed: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(store),
            googleOAuthSessionProvider.overrideWithValue(fakeOAuth),
            integrationSettingsProvider.overrideWith(
              () => _FixedCalIntegrationSettingsNotifier(
                const IntegrationSettings(
                  googleCalendarEnabled: true,
                  googleTasksEnabled: true,
                ),
              ),
            ),
          ],
          child: _wrap(
            CalendarScreen(clock: () => DateTime.utc(2026, 12, 23)),
            size: size,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Single re-auth banner + Google 로그인 button (never duplicated).
      expect(
        find.byKey(const ValueKey('calendar_google_reauth_banner')),
        findsOneWidget,
      );
      expect(find.text('이 기기에서 Google 계정 다시 로그인이 필요합니다.'), findsOneWidget);
      final loginBtn = find.byKey(
        const ValueKey('calendar_google_reauth_button'),
      );
      expect(loginBtn, findsOneWidget);

      await tester.tap(loginBtn);
      await tester.pumpAndSettle();

      await fakeOAuth.currentAccount();
      expect(await fakeOAuth.currentAccount(), isNotNull);
      expect(
        find.byKey(const ValueKey('calendar_google_reauth_banner')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'TodoAuthoringModal lets user pick writable calendar profile on schedule save and renders cleanly across 360/768/1440',
    (tester) async {
      final store = TdayStore(seed: false)
        ..upsertKnownGoogleCalendar(
          const GoogleCalendarInfo(
            id: 'byou0070@gmail.com',
            summary: 'byou0070@gmail.com',
            primary: true,
            accessRole: 'owner',
          ),
        )
        ..upsertKnownGoogleCalendar(
          const GoogleCalendarInfo(
            id: 'family',
            summary: '가족',
            accessRole: 'owner',
          ),
        )
        ..upsertKnownGoogleCalendar(
          const GoogleCalendarInfo(
            id: 'holidays',
            summary: '대한민국의 휴일',
            accessRole: 'reader',
          ),
        )
        ..setSelectedGoogleCalendarIds(const {
          'byou0070@gmail.com',
          'family',
          'holidays',
        }, primaryCalendarId: 'byou0070@gmail.com');

      for (final size in const [
        Size(360, 840),
        Size(768, 900),
        Size(1440, 900),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tdayStoreSourceProvider.overrideWithValue(store),
              integrationSettingsProvider.overrideWith(
                () => _FixedCalIntegrationSettingsNotifier(
                  const IntegrationSettings(googleCalendarEnabled: false),
                ),
              ),
            ],
            child: MaterialApp(
              theme: TdayTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: size.width == 360
                      ? const TextScaler.linear(1.3)
                      : TextScaler.noScaling,
                ),
                child: Scaffold(
                  body: CalendarScreen(
                    key: ValueKey('profile_picker_$size'),
                    clock: () => DateTime(2026, 12, 23, 10, 0),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // On 1440x900, open TodoAuthoringModal -> switch to 예정 -> select 가족 -> save.
      await tester.tap(find.text('일정·루틴 작성').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('예정').last);
      await tester.pumpAndSettle();

      expect(find.text('저장할 캘린더 프로필'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('todo_authoring_profile_byou0070@gmail.com')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('todo_authoring_profile_family')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('todo_authoring_profile_holidays')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('todo_authoring_profile_family')),
      );
      await tester.enterText(find.widgetWithText(TextField, '제목'), '가족 저녁 외식');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      final saved = store.todos.firstWhere((t) => t.title == '가족 저녁 외식');
      expect(saved.type, TodoType.schedule);
      expect(saved.externalCalendarId, 'family');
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
  Future<void> syncAll({
    bool? calendarEnabled,
    bool? tasksEnabled,
    bool force = false,
  }) async {}
}
