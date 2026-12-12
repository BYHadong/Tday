import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/calendar/presentation/calendar_screen.dart';
import 'package:tday/theme/tday_theme.dart';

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
  testWidgets('CalendarScreen renders narrow 390x844 and switches tabs',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore();
    await tester.pumpWidget(
      _wrap(CalendarScreen(store: store), size: const Size(390, 844)),
    );

    expect(find.text('할일'), findsOneWidget);
    expect(find.text('예정'), findsOneWidget);
    expect(find.text('습관'), findsOneWidget);

    await tester.tap(find.text('예정'));
    await tester.pumpAndSettle();
    expect(find.text('AI 초안'), findsOneWidget);

    await tester.tap(find.text('습관'));
    await tester.pumpAndSettle();
    expect(find.textContaining('연속'), findsWidgets);
  });

  testWidgets('CalendarScreen renders wide 1440x900 7:3 split', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore();
    await tester.pumpWidget(
      _wrap(CalendarScreen(store: store), size: const Size(1440, 900)),
    );

    expect(find.text('루틴 달성'), findsOneWidget);
    expect(find.text('지출'), findsOneWidget);
  });

  testWidgets('CalendarScreen renders empty state when UiStateMode.empty',
      (tester) async {
    final store = TdayStore()..setUiStateMode(UiStateMode.empty);
    await tester.pumpWidget(_wrap(CalendarScreen(store: store)));

    expect(find.text('캘린더 일정이 없습니다'), findsOneWidget);
  });
}
