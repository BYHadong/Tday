import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/ledger/presentation/ledger_dialogs.dart';
import 'package:tday/theme/tday_theme.dart';

void main() {
  testWidgets(
    'ManualExpenseAddDialog renders without overflow on 360x800 (1.0x & 1.3x) with long activity title',
    (tester) async {
      final store = TdayStore(seed: false)
        ..upsertActivity(
          ActivityBlock(
            id: 'long_act',
            title: '아주 긴 일과 제목 테스트 — 모바일 좁은 화면에서 드롭다운이 절대 오른쪽으로 넘치지 않아야 합니다 1234567890',
            startUtc: DateTime(2026, 12, 24, 10, 0).toUtc(),
            endUtc: DateTime(2026, 12, 24, 11, 0).toUtc(),
            categoryId: 'cat_work',
            updatedAtUtc: DateTime.utc(2026, 12, 24),
          ),
        );

      for (final scale in const [1.0, 1.3]) {
        const size = Size(360, 800);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: TdayTheme.light,
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: ManualExpenseAddDialog(
                  store: store,
                  initialDate: DateTime(2026, 12, 24),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('expense_add_date_field')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('expense_add_time_field')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }

      // Select the long activity in dropdown and save an expense.
      await tester.ensureVisible(find.text('연결 안 함'));
      await tester.tap(find.text('연결 안 함'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('아주 긴 일과 제목 테스트').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '가맹점 / 내용'),
        '스타벅스',
      );
      await tester.enterText(find.widgetWithText(TextField, '금액'), '5500');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(store.payments.length, 1);
      expect(store.payments.first.merchant, '스타벅스');
      expect(store.payments.first.activityBlockId, 'long_act');
      expect(tester.takeException(), isNull);
    },
  );
}
