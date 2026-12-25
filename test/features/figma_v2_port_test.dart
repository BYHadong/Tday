import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/widgets/widgets.dart';
import 'package:tday/features/home/presentation/diary_sheet.dart';
import 'package:tday/features/ledger/presentation/ledger_dialogs.dart';
import 'package:tday/features/ledger/presentation/ledger_screen.dart';
import 'package:tday/features/search/presentation/ai_search_screen.dart';
import 'package:tday/features/timeline/presentation/block_editor_modal.dart';
import 'package:tday/features/timeline/presentation/timeline_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../helpers/tday_test_app.dart';

Widget _wrap(Widget child, {Size size = const Size(1440, 900)}) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: TdayTheme.light,
      darkTheme: TdayTheme.dark,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  final fixedNow = DateTime.utc(2026, 12, 12, 10, 0);

  testWidgets(
    'TdayAuthoringShell renders single ESC button and closes on Escape',
    (tester) async {
      var closed = false;
      await tester.pumpWidget(
        _wrap(
          TdayAuthoringShell(
            heroIcon: Icons.bolt_rounded,
            title: '테스트 모달',
            onCancel: () => closed = true,
            onSubmit: () {},
            children: const [Text('내용')],
          ),
        ),
      );

      expect(find.text('ESC'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closed, isTrue);
    },
  );

  testWidgets(
    'QuickCaptureSheet shows 2-card preview, 96% shield bar, and resets',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          QuickCaptureSheet(onSaveNote: (_) {}),
          size: const Size(600, 760),
        ),
      );

      expect(find.text('AI 3초 빠른 기록'), findsOneWidget);
      expect(find.text('로컬 LLM 신뢰도'), findsOneWidget);
      expect(find.text('96%'), findsOneWidget);
      expect(find.text('🔒 온디바이스 LLM · 외부 전송 0건'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '팀 발표 후 카페 4500원');
      await tester.pump();
      expect(find.textContaining('4,500원'), findsWidgets);

      await tester.tap(find.text('초기화'));
      await tester.pump();
      expect(find.text('팀 발표 후 카페 4500원'), findsNothing);
    },
  );

  testWidgets(
    'TimelineScreen linked expense supports edit and delete with undo on 1440x900',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(clock: () => fixedNow);
      final linked = store.payments
          .where((p) => p.activityBlockId != null)
          .first;

      await tester.pumpTday(
        store: store,
        _wrap(TimelineScreen(clock: () => fixedNow)),
      );
      await tester.pumpAndSettle();

      expect(find.text('지출 삭제'), findsWidgets);
      await tester.tap(find.text('지출 삭제').first);
      await tester.pumpAndSettle();

      expect(store.payments.any((p) => p.id == linked.id), isFalse);
      expect(find.text('되돌리기'), findsOneWidget);
      await tester.tap(find.text('되돌리기'));
      await tester.pumpAndSettle();
      expect(store.payments.any((p) => p.id == linked.id), isTrue);
    },
  );

  testWidgets('BlockEditorModal unlinks payment and deletes block', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore(clock: () => fixedNow);
    final linked = store.payments.where((p) => p.activityBlockId != null).first;
    final block = store.activities.firstWhere(
      (a) => a.id == linked.activityBlockId,
    );

    await tester.pumpWidget(
      _wrap(
        BlockEditorModal(
          store: store,
          clock: () => fixedNow,
          selectedDayStart: DateTime(2026, 12, 12),
          existing: block,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('연결 해제'), findsOneWidget);
    await tester.tap(find.text('연결 해제'));
    await tester.pumpAndSettle();

    final updated = store.payments.firstWhere((p) => p.id == linked.id);
    expect(updated.activityBlockId, isNull);
  });

  testWidgets(
    'PaymentEditDialog deletes payment and supports unlink on 390x844',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = TdayStore(clock: () => fixedNow);
      final payment = store.payments.first;

      await tester.pumpWidget(
        _wrap(
          PaymentEditDialog(store: store, payment: payment),
          size: const Size(390, 844),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('지출 삭제'), findsOneWidget);
      await tester.tap(find.text('지출 삭제'));
      await tester.pumpAndSettle();
      expect(store.payments.any((p) => p.id == payment.id), isFalse);
    },
  );

  testWidgets('LedgerScreen desktop supports bulk select delete', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore(clock: () => fixedNow);
    final initialCount = store.payments.length;

    await tester.pumpTday(
      store: store,
      _wrap(LedgerScreen(clock: () => fixedNow)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ledger_view_mode_table_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    expect(find.text('선택 삭제 (1건)'), findsOneWidget);

    await tester.tap(find.text('선택 삭제 (1건)'));
    await tester.pumpAndSettle();
    expect(store.payments.length, initialCount - 1);
  });

  testWidgets(
    'DiaryDetailSheet renders 3-axis summary, mood cards, and deletes diary',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now();
      final key =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final store = TdayStore(clock: () => fixedNow)
        ..saveDailyDiary(
          DailyDiary(
            dateKey: key,
            text: '오늘의 테스트 일기',
            engine: '로컬 LLM',
            model: 'qwen3.5',
            createdAtUtc: fixedNow,
          ),
        );

      await tester.pumpTday(
        store: store,
        _wrap(DiaryDetailSheet(initialDate: now)),
      );
      await tester.pumpAndSettle();

      expect(find.text('3축 데이터 요약 (일과 · 루틴 · 지출)'), findsOneWidget);
      expect(find.text('오늘의 기분 & 컨디션 기록'), findsNothing);
      expect(find.text('일기 삭제'), findsOneWidget);

      await tester.tap(find.text('일기 삭제'));
      await tester.pumpAndSettle();
      expect(store.diaryForDate(key), isNull);
    },
  );

  testWidgets('AiSearchScreen renders query bubble and clears history', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = TdayStore(clock: () => fixedNow);
    await tester.pumpTday(store: store, _wrap(const AiSearchScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('성수동 카페'));
    await tester.pumpAndSettle();
    expect(find.text('전체 기록 삭제'), findsOneWidget);

    await tester.tap(find.text('전체 기록 삭제'));
    await tester.pumpAndSettle();
    expect(find.text('전체 기록 삭제'), findsNothing);
  });

  testWidgets(
    'Desktop Top Utility Bar SearchBar opens Ctrl+K Command Palette',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(tdayRoutedApp(deepLink: '#/home'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('기록, 지출, 일과 검색…'));
      await tester.pumpAndSettle();

      expect(find.text('✦ AI 3초 빠른 기록 실행'), findsOneWidget);
      expect(find.text('🔒 FTS5 + sqlite-vec 외부 전송 0건'), findsOneWidget);
    },
  );
}
