import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/export_import/export_import.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

void main() {
  Widget wrap(Widget child, {Size size = const Size(390, 844)}) {
    return MediaQuery(
      data: MediaQueryData(size: size),
      child: MaterialApp(
        theme: TdayTheme.light,
        home: SizedBox(width: size.width, height: size.height, child: child),
      ),
    );
  }

  testWidgets(
    'ExportImportScreen previews export and commits sample CSV import',
    (tester) async {
      final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));
      final initialCount = store.payments.length;

      await tester.pumpTday(
        store: store,
        wrap(ExportImportScreen(clock: () => DateTime.utc(2026, 12, 11))),
      );

      expect(find.text('기간 선택'), findsOneWidget);
      await tester.tap(find.text('Markdown (Obsidian)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('가져오기 (Import)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('샘플 CSV 미리보기'));
      await tester.pumpAndSettle();
      expect(find.text('성수동 카페'), findsOneWidget);

      await tester.tap(find.text('일괄 가져오기'));
      await tester.pumpAndSettle();
      expect(store.payments.length, greaterThan(initialCount));
    },
  );

  testWidgets('ExportImportScreen renders wide layout and empty state', (
    tester,
  ) async {
    final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));

    await tester.pumpTday(
      store: store,
      wrap(
        ExportImportScreen(clock: () => DateTime.utc(2026, 12, 11)),
        size: const Size(1440, 900),
      ),
    );

    expect(find.text('기간 선택'), findsOneWidget);

    tester.setTdayUiState(UiStateMode.empty);
    await tester.pumpAndSettle();
    expect(find.text('기록이 아직 없습니다'), findsOneWidget);
  });
}
