import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/settings/presentation/categories_screen.dart';
import 'package:tday/features/settings/presentation/llm_settings_screen.dart';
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

  testWidgets('CategoriesScreen switches tabs and adds category', (
    tester,
  ) async {
    final store = TdayStore();
    await tester.pumpTday(
      store: store,
      _wrap(CategoriesScreen(), size: const Size(1440, 900)),
    );

    await tester.tap(find.text('지출'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '테스트카테고리');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(find.text('테스트카테고리'), findsOneWidget);
  });

  testWidgets(
    'LlmSettingsScreen tests Ollama connection and requires BYOK consent',
    (tester) async {
      final store = TdayStore();
      await tester.pumpTday(
        store: store,
        _wrap(LlmSettingsScreen(), size: const Size(1440, 900)),
      );

      await tester.tap(find.text('연결 테스트'));
      await tester.pumpAndSettle();
      expect(find.text('연결 성공 (localhost:11434)'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('BYOK (외부 API 키 직접 입력)'), 200);
      await tester.tap(find.text('BYOK (외부 API 키 직접 입력)'));
      await tester.pumpAndSettle();
      expect(find.text('외부 API(BYOK) 데이터 전송 동의'), findsOneWidget);

      await tester.tap(find.text('동의하고 활성화'));
      await tester.pumpAndSettle();
      expect(store.llmConfig.isLocalOnly, isFalse);
    },
  );

  testWidgets('CategoriesScreen edits category type from 시간 to 공통', (
    tester,
  ) async {
    final store = TdayStore();
    await tester.pumpRoutedScreen(const CategoriesScreen(), store: store);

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
