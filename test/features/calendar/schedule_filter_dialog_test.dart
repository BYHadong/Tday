import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/features/calendar/presentation/calendar_profile_palette.dart';
import 'package:tday/features/calendar/presentation/calendar_schedule_grouping.dart';
import 'package:tday/features/calendar/presentation/schedule_filter_dialog.dart';
import 'package:tday/theme/tday_theme.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: TdayTheme.light,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  testWidgets(
    'tapping a profile from all-selected unchecks only that profile and re-checking restores all',
    (tester) async {
      ScheduleFilterConfig? result;
      const profiles = <ScheduleFilterProfileOption>[
        (
          key: 'p1',
          label: '기본 캘린더',
          accent: Colors.blue,
          isPrimary: true,
          count: 2,
        ),
        (
          key: 'p2',
          label: '가천대 일정',
          accent: Colors.green,
          isPrimary: false,
          count: 0,
        ),
        (
          key: 'p3',
          label: '개인',
          accent: Colors.purple,
          isPrimary: false,
          count: 1,
        ),
      ];

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showScheduleFilterDialog(
                  context,
                  initialConfig: const ScheduleFilterConfig(),
                  availableProfiles: profiles,
                  categoryCounts: const {},
                  allGroups: const [],
                  upcomingReservations: const [],
                  profileColors: const {
                    'p1': CalendarProfileColorStyle(
                      calendarId: 'p1',
                      label: '기본 캘린더',
                      accent: Colors.blue,
                      pillBg: Colors.blue,
                      pillFg: Colors.white,
                      isPrimary: true,
                    ),
                    'p2': CalendarProfileColorStyle(
                      calendarId: 'p2',
                      label: '가천대 일정',
                      accent: Colors.green,
                      pillBg: Colors.green,
                      pillFg: Colors.white,
                      isPrimary: false,
                    ),
                    'p3': CalendarProfileColorStyle(
                      calendarId: 'p3',
                      label: '개인',
                      accent: Colors.purple,
                      pillBg: Colors.purple,
                      pillFg: Colors.white,
                      isPrimary: false,
                    ),
                  },
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Tapping index 1 ('가천대 일정') unchecks ONLY 'p2' (keeps 'p1' & 'p3').
      await tester.tap(find.text('가천대 일정'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('적용 ('));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.selectedProfileKeys, {'p1', 'p3'});

      // Re-open with {'p1', 'p3'} and tap '가천대 일정' again -> normalizes to empty (all selected).
      ScheduleFilterConfig? restored;
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                restored = await showScheduleFilterDialog(
                  context,
                  initialConfig: result!,
                  availableProfiles: profiles,
                  categoryCounts: const {},
                  allGroups: const [],
                  upcomingReservations: const [],
                  profileColors: const {},
                );
              },
              child: const Text('reopen'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('reopen'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('가천대 일정'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('적용 ('));
      await tester.pumpAndSettle();
      expect(restored, isNotNull);
      expect(restored!.selectedProfileKeys, isEmpty);
    },
  );

  test('buildProfileScheduleSections emits 0-event selected profiles', () {
    final sections = buildProfileScheduleSections(
      allGroups: const [],
      upcomingReservations: const [],
      profileColors: const {
        'p1': CalendarProfileColorStyle(
          calendarId: 'p1',
          label: '기본 캘린더',
          accent: Colors.blue,
          pillBg: Colors.blue,
          pillFg: Colors.white,
          isPrimary: true,
        ),
        'p2': CalendarProfileColorStyle(
          calendarId: 'p2',
          label: '가천대 일정',
          accent: Colors.green,
          pillBg: Colors.green,
          pillFg: Colors.white,
          isPrimary: false,
        ),
      },
      filterConfig: const ScheduleFilterConfig(),
      primaryCalendarId: 'p1',
      selectedProfileKeys: const ['p1', 'p2'],
    );

    expect(sections.length, 2);
    expect(sections.map((s) => s.label), containsAll(['기본 캘린더', '가천대 일정']));
    expect(sections.every((s) => s.totalCount == 0), isTrue);
  });
}
