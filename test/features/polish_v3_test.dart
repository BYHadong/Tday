import 'dart:convert';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_backup/google_drive_photo_service.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/llm_router.dart';
import 'package:tday/core/platform/local_llm_service.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/core/widgets/widgets.dart';
import 'package:tday/features/ledger/presentation/ledger_expense_overview.dart';
import 'package:tday/features/ledger/presentation/ledger_screen.dart';
import 'package:tday/features/timeline/data/timeline_ai_generator.dart';
import 'package:tday/features/timeline/presentation/block_editor_modal.dart';
import 'package:tday/features/timeline/presentation/timeline_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../helpers/tday_test_app.dart';

class _StubLocalLlm implements LocalLlmService {
  _StubLocalLlm(this.responseJson);
  final String responseJson;

  @override
  Future<HardwareProfile?> detectHardware() async => null;

  @override
  Future<LlmExtractionResult> extractNotificationJson({
    required String notificationText,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => LlmExtractionResult.fallbackFromNotification(notificationText);

  @override
  Future<String> generateRagAnswer({
    required String query,
    required List<String> retrievedChunks,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => responseJson;

  @override
  Future<String> generateStructuredText({
    required String systemPrompt,
    required String userPrompt,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
    bool formatJson = false,
    double temperature = 0.3,
    void Function(int charCount)? onTokenProgress,
  }) async => responseJson;

  @override
  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => responseJson;

  @override
  Future<List<String>> listInstalledModels({Uri? endpoint}) async => const [];

  @override
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint}) =>
      const Stream.empty();

  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) =>
      recommendLlmModelForTier(tier);
}

class _StubCloudLlm implements CloudLlmClient {
  @override
  Future<String> generateText({
    required CloudLlmProvider provider,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userPrompt,
    double temperature = 0.3,
    int maxTokens = 1024,
    bool jsonMode = false,
  }) async => '';

  @override
  Future<List<String>> listModels({
    required CloudLlmProvider provider,
    required String apiKey,
  }) async => const [];
}

void main() {
  testWidgets(
    'showTdaySnackBar uses 1-second duration and replaces active SnackBar',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  TextButton(
                    onPressed: () => showTdaySnackBar(ctx, message: '첫 번째 알림'),
                    child: const Text('First'),
                  ),
                  TextButton(
                    onPressed: () => showTdaySnackBar(ctx, message: '두 번째 알림'),
                    child: const Text('Second'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('First'));
      await tester.pump();
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.duration, const Duration(seconds: 1));
      expect(find.text('첫 번째 알림'), findsOneWidget);

      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();
      expect(find.text('첫 번째 알림'), findsNothing);
      expect(find.text('두 번째 알림'), findsOneWidget);
    },
  );

  testWidgets(
    'TdayCloudImage does not throw synchronous setState in initState when remote file is missing',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: TdayTheme.light,
            home: const Scaffold(
              body: TdayCloudImage(
                localPath: '/nonexistent/mobile/photo_123.jpg',
                driveFileId: 'drive_abc_123',
                width: 48,
                height: 48,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BlockEditorModal preserves photoCloudIds and uses auto-expanding memo field',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.utc(2026, 12, 25, 2, 0);
      final store = TdayStore(clock: () => now, seed: false);
      final block = ActivityBlock(
        id: 'act_keep_cloud',
        title: '운전면허 발급',
        startUtc: now,
        endUtc: now.add(const Duration(hours: 1)),
        categoryId: 'cat_work',
        note: '초기 메모',
        photoPaths: const ['/data/user/0/photo_a.jpg'],
        photoCloudIds: const {
          '/data/user/0/photo_a.jpg': 'drv_1',
          'photo_a.jpg': 'drv_1',
        },
        sourceVersion: SourceVersion.userEdited,
        updatedAtUtc: now,
      );
      store.upsertActivity(block);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreProvider.overrideWith((_) => store),
            googleDrivePhotoServiceProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: Scaffold(
              body: BlockEditorModal(
                store: store,
                clock: () => now,
                selectedDayStart: DateTime(2026, 12, 25),
                existing: block,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final memoField = tester.widget<TextField>(
        find.widgetWithText(TextField, '초기 메모'),
      );
      expect(memoField.minLines, 2);
      expect(memoField.maxLines, isNull);

      await tester.ensureVisible(find.text('변경 저장'));
      await tester.tap(find.text('변경 저장'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final updated = store.activities.singleWhere(
        (a) => a.id == 'act_keep_cloud',
      );
      expect(updated.photoCloudIds, {
        '/data/user/0/photo_a.jpg': 'drv_1',
        'photo_a.jpg': 'drv_1',
      });
    },
  );

  test('TimelineAiGenerator protects manual, userEdited, and imported blocks over overlapping aiDraft', () async {
    final now = DateTime.utc(2026, 12, 25, 5, 0);
    final store = TdayStore(clock: () => now, seed: false);
    final day = DateTime(2026, 12, 25);

    store.upsertActivity(
      ActivityBlock(
        id: 'manual_blk',
        title: '직접 작성',
        startUtc: DateTime(2026, 12, 25, 9, 0).toUtc(),
        endUtc: DateTime(2026, 12, 25, 10, 0).toUtc(),
        categoryId: 'cat_work',
        sourceVersion: SourceVersion.manual,
        updatedAtUtc: now,
      ),
    );
    store.upsertActivity(
      ActivityBlock(
        id: 'imported_blk',
        title: '가져온 일정',
        startUtc: DateTime(2026, 12, 25, 11, 0).toUtc(),
        endUtc: DateTime(2026, 12, 25, 12, 0).toUtc(),
        categoryId: 'cat_study',
        sourceVersion: SourceVersion.imported,
        updatedAtUtc: now,
      ),
    );
    store.upsertActivity(
      ActivityBlock(
        id: 'stale_ai_overlap',
        title: '겹치는 옛날 AI',
        startUtc: DateTime(2026, 12, 25, 9, 30).toUtc(),
        endUtc: DateTime(2026, 12, 25, 10, 30).toUtc(),
        categoryId: 'cat_other',
        sourceVersion: SourceVersion.aiDraft,
        updatedAtUtc: now,
      ),
    );
    store.upsertVoiceTranscript(
      VoiceTranscriptSegment(
        id: 'seg_1',
        chunkId: 'c1',
        dateKey: '2026-12-25',
        startedAtUtc: DateTime(2026, 12, 25, 14, 0).toUtc(),
        endedAtUtc: DateTime(2026, 12, 25, 15, 0).toUtc(),
        startOffsetMs: 0,
        endOffsetMs: 60000,
        text: '오후 개발',
        updatedAtUtc: now,
      ),
    );

    final aiJson = jsonEncode({
      'activities': [
        {
          'title': 'AI 겹침1',
          'start': '09:15',
          'end': '09:45',
          'categoryId': 'cat_work',
        },
        {
          'title': 'AI 겹침2',
          'start': '11:15',
          'end': '11:45',
          'categoryId': 'cat_study',
        },
        {
          'title': 'AI 오후 개발',
          'start': '14:00',
          'end': '15:00',
          'categoryId': 'cat_work',
        },
      ],
    });
    final router = LlmRouter(
      readConfig: () => const LlmConfig(modelName: 'gemma4:e4b'),
      secretStore: InMemorySecretStore(),
      localLlm: _StubLocalLlm(aiJson),
      cloudLlm: _StubCloudLlm(),
    );
    final res = await TimelineAiGenerator(
      router: router,
      clock: () => now,
    ).generateForDate(store: store, localDate: day);

    expect(res.createdCount, 1);
    expect(res.skippedUserEditedCount, 2);
    expect(store.activities.any((a) => a.id == 'stale_ai_overlap'), isFalse);
    expect(store.activities.any((a) => a.id == 'manual_blk'), isTrue);
    expect(store.activities.any((a) => a.id == 'imported_blk'), isTrue);
  });

  testWidgets(
    'TimelineScreen hides AI generate button on Android and shows it on Windows',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.utc(2026, 12, 25, 2, 0);
      final store = TdayStore(clock: () => now, seed: false);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpTday(
        store: store,
        MaterialApp(
          theme: TdayTheme.light,
          home: TimelineScreen(clock: () => now),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('timeline_ai_generate_button')),
        findsNothing,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.pumpTday(
        store: store,
        MaterialApp(
          theme: TdayTheme.light,
          home: TimelineScreen(clock: () => now),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('timeline_ai_generate_button')),
        findsOneWidget,
      );
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'LedgerStatsTitleTabs pins trailing export button flush to the right edge',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SizedBox(
              width: 390,
              child: LedgerStatsTitleTabs(
                isLedgerSelected: false,
                onSelectLedger: () {},
                onSelectStats: () {},
                trailing: IconButton(
                  key: const ValueKey('stats_export_btn'),
                  onPressed: () {},
                  icon: const Icon(Icons.ios_share_rounded),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(
        find.byKey(const ValueKey('stats_export_btn')),
      );
      expect(rect.right, closeTo(390.0, 2.0));
    },
  );

  testWidgets(
    'LedgerExpenseFilterStrip opens category icon dialog and removes redundant period dropdown',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = TdayStore(seed: false);
      String? picked;

      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: LedgerExpenseFilterStrip(
                isDesktop: false,
                categories: store.categories,
                selectedCategoryId: 'all',
                statusFilter: 'all',
                selectedDateFilter: null,
                reviewCount: 0,
                desktopTableMode: false,
                selectedIds: const {},
                onSearchChanged: (_) {},
                onStatusChanged: (_) {},
                onCategoryChanged: (v) => picked = v,
                onClearDateFilter: () {},
                onToggleDesktopTableMode: (_) {},
                onBulkChangeCategory: (_) {},
                onBulkDeleteSelected: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Redundant period dropdown removed
      expect(find.text('12월만'), findsNothing);
      expect(find.text('전체 기간'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('ledger_category_filter_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('전체 카테고리'), findsOneWidget);
      expect(find.byType(TdayCategoryBadgeAvatar), findsWidgets);

      await tester.tap(
        find.byKey(const ValueKey('ledger_cat_option_cat_food')),
      );
      await tester.pumpAndSettle();
      expect(picked, 'cat_food');
    },
  );

  testWidgets(
    'QuickCaptureSheet removes LLM confidence bar while keeping auto-category chips',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: QuickCaptureSheet(onSaveNote: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('자동 분류 카테고리'), findsOneWidget);
      expect(find.text('로컬 LLM 신뢰도'), findsNothing);
      expect(find.text('96%'), findsNothing);
      expect(find.byType(TdayAiConfidenceShieldBar), findsNothing);
      expect(find.textContaining('학업/일정'), findsOneWidget);
    },
  );

  testWidgets(
    'LedgerScreen wraps action buttons inside 344x882 at 1.3x text scale',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(344, 882));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.utc(2026, 12, 25, 2, 0);
      final store = TdayStore(clock: () => now, seed: false);

      await tester.pumpTday(
        store: store,
        MediaQuery(
          data: const MediaQueryData(
            size: Size(344, 882),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            theme: TdayTheme.light,
            home: Scaffold(body: LedgerScreen(clock: () => now)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('명세서 CSV 업로드')).right,
        lessThanOrEqualTo(344.0),
      );
      expect(
        tester.getRect(find.text('지출 추가')).right,
        lessThanOrEqualTo(344.0),
      );
    },
  );

  testWidgets(
    'LedgerExpenseFilterStrip category dialog clips scrolled list and shows Divider',
    (tester) async {
      final now = DateTime.utc(2026, 12, 25, 2, 0);
      final store = TdayStore(clock: () => now, seed: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: LedgerExpenseFilterStrip(
                isDesktop: true,
                categories: store.categories,
                selectedCategoryId: 'all',
                statusFilter: 'all',
                selectedDateFilter: null,
                reviewCount: 0,
                desktopTableMode: false,
                selectedIds: const {},
                onSearchChanged: (_) {},
                onStatusChanged: (_) {},
                onCategoryChanged: (_) {},
                onClearDateFilter: () {},
                onToggleDesktopTableMode: (_) {},
                onBulkChangeCategory: (_) {},
                onBulkDeleteSelected: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('ledger_category_filter_button')),
      );
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.byType(Divider)),
        findsOneWidget,
      );
      final scroll = tester.widget<SingleChildScrollView>(
        find.descendant(
          of: dialog,
          matching: find.byType(SingleChildScrollView),
        ),
      );
      expect(scroll.clipBehavior, Clip.hardEdge);
      final clippedMat = tester
          .widgetList<Material>(
            find.descendant(of: dialog, matching: find.byType(Material)),
          )
          .where((m) => m.clipBehavior == Clip.hardEdge);
      expect(clippedMat, isNotEmpty);
    },
  );
}
