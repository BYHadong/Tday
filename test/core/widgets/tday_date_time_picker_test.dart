import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/widgets/tday_date_time_picker.dart';
import 'package:tday/theme/tday_theme.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: TdayTheme.light,
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'TdayTimePickerField opens 15-min anchored overlay with check and updates on tap',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      TimeOfDay? changed;
      await tester.pumpWidget(
        _wrap(
          Padding(
            padding: const EdgeInsets.all(24),
            child: TdayTimePickerField(
              label: '시작 시간',
              time: const TimeOfDay(hour: 13, minute: 30),
              onChanged: (t) => changed = t,
            ),
          ),
        ),
      );

      expect(find.text('13:30'), findsOneWidget);

      await tester.tap(find.text('13:30'));
      await tester.pumpAndSettle();

      // Overlay shows 15-min steps and check mark on current selection.
      expect(find.text('13:00'), findsOneWidget);
      expect(find.text('13:15'), findsOneWidget);
      expect(find.text('14:15'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.tap(find.text('14:15'));
      await tester.pumpAndSettle();

      expect(changed, const TimeOfDay(hour: 14, minute: 15));
      // Overlay closed.
      expect(find.text('13:00'), findsNothing);
    },
  );

  testWidgets(
    'TdayTimePickerField near bottom of 390x844 flips upward and stays inside viewport',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              child: TdayTimePickerField(
                label: '종료 시간',
                time: const TimeOfDay(hour: 15, minute: 0),
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('15:00'));
      await tester.pumpAndSettle();

      final listFinder = find.byType(ListView);
      expect(listFinder, findsOneWidget);
      final rect = tester.getRect(listFinder);
      expect(rect.top, greaterThanOrEqualTo(0.0));
      expect(rect.bottom, lessThanOrEqualTo(844.0));
      expect(tester.takeException(), isNull);
    },
  );
}
