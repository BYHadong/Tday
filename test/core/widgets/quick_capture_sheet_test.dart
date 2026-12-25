import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/widgets/tday_sheets.dart';
import 'package:tday/theme/tday_theme.dart';

void main() {
  testWidgets(
    'QuickCaptureSheet removes mood/amount/receipt dummy UI and links real unlinked payments',
    (tester) async {
      final now = DateTime.utc(2026, 12, 25, 3, 0);
      final store = TdayStore(clock: () => now, seed: false);
      store.upsertPayment(
        PaymentLog(
          id: 'pay_real_1',
          timestampUtc: now,
          amount: 6500,
          merchant: '메가커피',
          categoryId: 'cat_food',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: QuickCaptureSheet(
                store: store,
                initialDate: DateTime(2026, 12, 25),
                onSaveNote: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Removed dummy UI must be absent
      expect(find.text('영수증 첨부됨'), findsNothing);
      expect(find.text('금액 (선택, 원)'), findsNothing);
      expect(find.text('좋음'), findsNothing);
      expect(find.text('피곤'), findsNothing);

      // Real unlinked payment notification must appear
      expect(find.text('연결할 결제 알림 선택'), findsOneWidget);
      expect(find.text('메가커피'), findsOneWidget);

      // Multi-slot natural language input shows total badge + #1/#2
      await tester.enterText(
        find.byType(TextField).first,
        '09시부터 11시까지 개발하고 12시부터 13시까지 점심',
      );
      await tester.pumpAndSettle();

      expect(find.text('총 2개 타임라인 생성 예정'), findsOneWidget);
      expect(find.textContaining('#1'), findsOneWidget);
      expect(find.textContaining('#2'), findsOneWidget);
    },
  );
}
