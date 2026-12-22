import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/settings/presentation/categories_screen.dart';
import 'package:tday/features/settings/presentation/settings_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

Widget _wrap(Widget child, {Size size = const Size(390, 844)}) {
  return MaterialApp(
    theme: TdayTheme.light,
    darkTheme: TdayTheme.dark,
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: child,
    ),
  );
}

void main() {
  testWidgets(
    'SettingsScreen switches theme, opens 3-step restore and 2-step delete',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final store = TdayStore();
      await tester.pumpTday(store: store, _wrap(SettingsScreen()));

      expect(find.text('설정'), findsOneWidget);
      expect(find.text('클라우드 백업'), findsNothing);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(store.themeMode, ThemeMode.dark);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 불러오기 / 복원'));
      await tester.pumpAndSettle();
      expect(find.text('백업 복원 (1/3)'), findsOneWidget);
      await tester.tap(find.text('다음'));
      await tester.pumpAndSettle();
      expect(find.text('백업 암호를 입력해 주세요.'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('모든 로컬 데이터 영구 삭제'));
      await tester.pumpAndSettle();
      expect(find.text('모든 로컬 데이터 영구 삭제 (1/2)'), findsOneWidget);
    },
  );

  testWidgets(
    'CategoriesScreen switches tabs and adds category on Desktop master-detail',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = TdayStore();
      await tester.pumpTday(
        store: store,
        _wrap(CategoriesScreen(), size: const Size(1440, 900)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('지출').first);
      await tester.pumpAndSettle();
      expect(find.text('변경사항 저장'), findsOneWidget);

      await tester.tap(find.text('카테고리 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('category_editor_name_field')),
        '테스트카테고리',
      );
      await tester.tap(find.text('변경사항 저장'));
      await tester.pumpAndSettle();

      expect(find.text('테스트카테고리'), findsWidgets);
    },
  );

  testWidgets('CategoriesScreen edits category type from 시간 to 공통 on mobile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = TdayStore();
    await tester.pumpTday(
      store: store,
      _wrap(const CategoriesScreen(), size: const Size(390, 844)),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.edit_outlined), findsWidgets);
    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('공통').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(store.categories.any((c) => c.type == CategoryType.both), isTrue);
  });
}
