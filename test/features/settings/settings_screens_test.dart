import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/settings/presentation/categories_screen.dart';
import 'package:tday/features/settings/presentation/mobile_permissions_card.dart';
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

      await tester.scrollUntilVisible(
        find.text('백업 불러오기 / 복원'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 불러오기 / 복원'));
      await tester.pumpAndSettle();
      expect(find.text('백업 복원 (1/3)'), findsOneWidget);
      await tester.tap(find.text('다음'));
      await tester.pumpAndSettle();
      expect(find.text('백업 암호를 입력해 주세요.'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('모든 로컬 데이터 영구 삭제'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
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

  testWidgets(
    'SettingsScreen hides PC 로컬 LLM & BYOK on mobile/fold (< 1024) and shows it on desktop (>= 1024)',
    (tester) async {
      for (final size in const [Size(390, 844), Size(768, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpTday(
          store: TdayStore(seed: false),
          _wrap(const SettingsScreen(), size: size),
        );
        await tester.pumpAndSettle();

        expect(find.text('PC 로컬 LLM & BYOK'), findsNothing);
      }

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      await tester.pumpTday(
        store: TdayStore(seed: false),
        _wrap(const SettingsScreen(), size: const Size(1440, 900)),
      );
      await tester.pumpAndSettle();

      expect(find.text('PC 로컬 LLM & BYOK'), findsOneWidget);
    },
  );

  testWidgets(
    'SettingsScreen shows mobile permissions card and opens payment rules modal',
    (tester) async {
      for (final size in const [Size(390, 844), Size(768, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpTday(
          store: TdayStore(seed: false),
          _wrap(SettingsScreen(key: ValueKey('mob_$size')), size: size),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('모바일 권한 및 자동 수집'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('모바일 권한 및 자동 수집'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('결제 알림 수집 규칙 및 채널'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        final rulesFinder = find.text('결제 알림 수집 규칙 및 채널');
        await Scrollable.ensureVisible(
          tester.element(rulesFinder),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(rulesFinder);
        await tester.pumpAndSettle();

        expect(find.text('결제 알림 수집 규칙'), findsOneWidget);
        expect(find.text('카카오톡 금융 공식 알림톡'), findsOneWidget);
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'SettingsScreen omits mobile permissions card on desktop platforms',
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
    (tester) async {
      for (final size in const [Size(1440, 900), Size(800, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpTday(
          store: TdayStore(seed: false),
          _wrap(SettingsScreen(key: ValueKey('desk_$size')), size: size),
        );
        await tester.pumpAndSettle();

        expect(find.text('화면 및 일반'), findsOneWidget);
        expect(find.byType(MobilePermissionsSectionCard), findsNothing);
        expect(find.text('모바일 권한 및 자동 수집'), findsNothing);

        await tester.scrollUntilVisible(
          find.text('프라이버시 & 데이터 주권'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('프라이버시 & 데이터 주권'), findsOneWidget);
      }
    },
  );
}
