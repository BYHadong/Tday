import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/features/export_import/export_import.dart';
import 'package:tday/theme/tday_theme.dart' hide TdayTone;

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
      await tester.scrollUntilVisible(
        find.text('PDF A4 문서 뷰어'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('PDF A4 문서 뷰어'), findsOneWidget);
      expect(find.textContaining('<!DOCTYPE html>'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Excel·CSV 원본'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Excel·CSV 원본'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('CSV 스프레드시트 뷰어'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('CSV 스프레드시트 뷰어'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Markdown (Obsidian)'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Markdown (Obsidian)'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Markdown (Obsidian) 노트 뷰어'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Markdown (Obsidian) 노트 뷰어'), findsOneWidget);
      expect(find.text('속성 (Properties)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('export_raw_toggle_btn')));
      await tester.pumpAndSettle();
      expect(find.text('뷰어 보기'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('export_raw_toggle_btn')));
      await tester.pumpAndSettle();
      expect(find.text('원본 코드'), findsOneWidget);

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

  test('ImportMapper strips UTF-8 BOM and detects all 4 dataset kinds', () {
    const bomExpense = '\uFEFF날짜,가맹점,금액,카테고리\n2026-12-10,이타백,45923,취미\n';
    final expenseTable = ImportMapper.parseCsvTable(bomExpense);
    expect(expenseTable.headers.first, '날짜');
    expect(
      ImportMapper.detectDatasetKind(expenseTable.headers),
      ImportDatasetKind.expense,
    );

    const bomActivity =
        '\uFEFF날짜,시작,종료,익일종료,내용\n'
        '2026-12-10,22:00,00:00,Y,수면\n'
        '2026-12-11,07:00,08:00,,헬스장 PT\n';
    final actTable = ImportMapper.parseCsvTable(bomActivity);
    expect(
      ImportMapper.detectDatasetKind(actTable.headers),
      ImportDatasetKind.activity,
    );
    final actRows = ImportMapper.mapActivityTable(
      actTable,
      existingActivities: const [],
    );
    expect(actRows, hasLength(2));
    expect(actRows.first.isNextDayEnd, isTrue);
    expect(
      actRows.first.endUtc.difference(actRows.first.startUtc).inMinutes,
      120,
    );
    expect(actRows.first.categoryName, '수면');
    expect(actRows[1].categoryName, '운동');

    const bomPlan =
        '\uFEFF날짜,구분,내용\n'
        '2026-12-10,공부,플러터\n'
        '2026-12-10,예정,병원\n'
        '2026-12-10,할일,장보기\n';
    final planTable = ImportMapper.parseCsvTable(bomPlan);
    expect(
      ImportMapper.detectDatasetKind(planTable.headers),
      ImportDatasetKind.dailyPlan,
    );
    final planRows = ImportMapper.mapDailyPlanTable(
      planTable,
      existingTodos: const [],
    );
    expect(planRows.map((r) => r.todoType), [
      TodoType.habit,
      TodoType.schedule,
      TodoType.todo,
    ]);

    const bomSub =
        '\uFEFF이름,금액,카테고리,결제일\n'
        '유튜브 프리미엄,14900,구독,15\n'
        '총,181540,,0\n';
    final subTable = ImportMapper.parseCsvTable(bomSub);
    expect(
      ImportMapper.detectDatasetKind(subTable.headers),
      ImportDatasetKind.subscription,
    );
    final subRows = ImportMapper.mapSubscriptionTable(
      subTable,
      existingSubscriptions: const [],
    );
    expect(subRows, hasLength(1));
    expect(subRows.first.name, '유튜브 프리미엄');
  });

  testWidgets(
    'ExportImportScreen auto-creates categories, upgrades 운동 to both, and caps preview at 50 rows',
    (tester) async {
      final store = TdayStore(clock: () => DateTime.utc(2026, 12, 11));
      store.upsertCategory(
        Category(
          id: 'cat_workout',
          name: '운동',
          type: CategoryType.time,
          tone: TdayTone.values.first,
        ),
      );

      final buffer = StringBuffer('\uFEFF날짜,가맹점,금액,카테고리\n');
      for (var i = 0; i < 120; i++) {
        final cat = i == 0 ? '운동' : '취미';
        buffer.writeln('2026-12-10,항목$i,${1000 + i},$cat');
      }
      final bytes = Uint8List.fromList(utf8.encode(buffer.toString()));

      await tester.pumpTday(
        store: store,
        wrap(
          ExportImportScreen(
            clock: () => DateTime.utc(2026, 12, 11),
            onPickImportBytes: () async => bytes,
          ),
        ),
      );

      await tester.tap(find.text('가져오기 (Import)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('파일 선택 (.xlsx / .csv)'));
      await tester.pumpAndSettle();

      expect(find.text('외 70건 생략됨 (일괄 가져오기 시 전체 반영)'), findsOneWidget);

      await tester.tap(find.text('일괄 가져오기'));
      await tester.pumpAndSettle();

      final workout = store.categories.firstWhere((c) => c.name == '운동');
      expect(workout.type, CategoryType.both);
      expect(store.categories.any((c) => c.name == '취미'), isTrue);
    },
  );
}
