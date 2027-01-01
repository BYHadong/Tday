import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/llm_router.dart';
import 'package:tday/core/platform/local_llm_service.dart';
import 'package:tday/core/platform/pc_collector_bridge.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/core/utils/time_split.dart';
import 'package:tday/features/calendar/presentation/calendar_screen.dart';
import 'package:tday/features/home/presentation/home_screen.dart';
import 'package:tday/theme/tday_theme.dart';

class _FakeLocalLlm implements LocalLlmService {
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
  }) async => '시스템 로그를 바탕으로 작성한 AI 일기입니다.';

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
  }) async => '시스템 로그를 바탕으로 작성한 AI 일기입니다.';

  @override
  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => '시스템 로그를 바탕으로 작성한 AI 일기입니다.';

  @override
  Future<List<String>> listInstalledModels({Uri? endpoint}) async => const [];

  @override
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint}) =>
      const Stream.empty();

  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) =>
      recommendLlmModelForTier(tier);
}

class _FakeCloudLlm implements CloudLlmClient {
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

class _FakePcBridge implements PcCollectorBridge {
  @override
  Future<bool> configure({
    required bool trackingEnabled,
    required bool minimizeToTrayOnClose,
    required List<String> excludedExecutables,
  }) async => true;

  @override
  Future<List<DeviceActivitySession>> drainPcActivitySessions() async =>
      const [];

  @override
  Future<bool> isLaunchAtStartupEnabled() async => false;

  @override
  Stream<bool> get onTrackingToggledFromTray => const Stream.empty();

  @override
  Future<List<DeviceActivitySession>> queryPowerEvents({
    required int startUtcMs,
    required int endUtcMs,
  }) async => const [];

  @override
  Future<List<({String title, int visitTimeUtcMs})>> queryTempChromiumHistory({
    required String tempDbPath,
    required int startUtcMs,
    required int endUtcMs,
  }) async => const [];

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async => true;
}

Widget _wrapWithFakes(TdayStore store, Widget child) {
  final fakeRouter = LlmRouter(
    readConfig: () => store.llmConfig,
    secretStore: InMemorySecretStore(),
    localLlm: _FakeLocalLlm(),
    cloudLlm: _FakeCloudLlm(),
  );
  return ProviderScope(
    overrides: [
      tdayStoreSourceProvider.overrideWithValue(store),
      uiStateModeProvider.overrideWithBuild(
        (ref, notifier) => UiStateMode.content,
      ),
      llmRouterProvider.overrideWithValue(fakeRouter),
      pcCollectorBridgeProvider.overrideWithValue(_FakePcBridge()),
    ],
    child: MaterialApp(
      theme: TdayTheme.light,
      darkTheme: TdayTheme.dark,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  final fixedToday = DateTime(2027, 1, 1, 10, 0);
  final prevDay1 = DateTime(2026, 12, 30);
  final prevDay2 = DateTime(2026, 12, 31);

  TdayStore buildSeededStore() {
    final store = TdayStore(clock: () => fixedToday.toUtc(), seed: false);
    store.upsertActivity(
      ActivityBlock(
        id: 'act_1',
        title: '코드 정리',
        startUtc: DateTime(2026, 12, 31, 9, 0).toUtc(),
        endUtc: DateTime(2026, 12, 31, 11, 0).toUtc(),
        categoryId: store.categories.first.id,
        updatedAtUtc: fixedToday.toUtc(),
      ),
    );
    store.upsertDeviceActivitySessions([
      DeviceActivitySession(
        id: DeviceActivitySession.buildDeterministicId(
          devicePlatform: DevicePlatform.windows,
          kind: ActivitySessionKind.windowFocus,
          appId: 'Code.exe',
          startedAtUtc: DateTime(2026, 12, 30, 14, 0).toUtc(),
        ),
        devicePlatform: DevicePlatform.windows,
        kind: ActivitySessionKind.windowFocus,
        appId: 'Code.exe',
        appLabel: 'VS Code',
        startedAtUtc: DateTime(2026, 12, 30, 14, 0).toUtc(),
        endedAtUtc: DateTime(2026, 12, 30, 15, 0).toUtc(),
        updatedAtUtc: fixedToday.toUtc(),
      ),
    ]);
    return store;
  }

  testWidgets(
    'Windows desktop Home replaces AI briefing with missing diary card and batch writes',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = buildSeededStore();
        await tester.pumpWidget(
          _wrapWithFakes(store, HomeScreen(clock: () => fixedToday)),
        );
        await tester.pumpAndSettle();

        expect(find.text('오늘의 로컬 AI 브리핑'), findsNothing);
        expect(find.text('미작성한 일기'), findsOneWidget);
        expect(find.text('2일 미작성'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pc_home_batch_write_diaries_button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('pc_home_batch_write_diaries_button')),
        );
        await tester.pumpAndSettle();

        expect(store.diaryForDate(formatDateKey(prevDay1)), isNotNull);
        expect(store.diaryForDate(formatDateKey(prevDay2)), isNotNull);
        expect(find.text('모두 완료'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'Windows desktop Home shows missing diary card when only system logs exist',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = TdayStore(clock: () => fixedToday.toUtc(), seed: false);
        store.upsertDeviceActivitySessions([
          DeviceActivitySession(
            id: DeviceActivitySession.buildDeterministicId(
              devicePlatform: DevicePlatform.windows,
              kind: ActivitySessionKind.windowFocus,
              appId: 'Code.exe',
              startedAtUtc: DateTime(2026, 12, 30, 14, 0).toUtc(),
            ),
            devicePlatform: DevicePlatform.windows,
            kind: ActivitySessionKind.windowFocus,
            appId: 'Code.exe',
            appLabel: 'VS Code',
            startedAtUtc: DateTime(2026, 12, 30, 14, 0).toUtc(),
            endedAtUtc: DateTime(2026, 12, 30, 15, 0).toUtc(),
            updatedAtUtc: fixedToday.toUtc(),
          ),
        ]);

        await tester.pumpWidget(
          _wrapWithFakes(store, HomeScreen(clock: () => fixedToday)),
        );
        await tester.pumpAndSettle();

        expect(find.text('오늘 기록이 아직 없습니다'), findsNothing);
        expect(find.text('미작성한 일기'), findsOneWidget);
        expect(find.text('1일 미작성'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'Windows desktop Calendar shows missing-diary badges and check banner',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = buildSeededStore();
        await tester.pumpWidget(
          _wrapWithFakes(store, CalendarScreen(clock: () => fixedToday)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('pc_calendar_missing_diary_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('일기가 아직 작성되지 않았습니다'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pc_calendar_missing_diary_checkbox')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('pc_calendar_missing_diary_checkbox')),
        );
        await tester.pumpAndSettle();
        expect(find.text('✓ 미작성'), findsWidgets);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'Android mobile and unfolded foldable hide all missing-diary UI even with BYOK config',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        for (final size in const [Size(390, 844), Size(834, 1194)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final store = buildSeededStore();
          store.updateLlmConfig(
            store.llmConfig.copyWith(
              isLocalOnly: false,
              cloudProvider: 'openai',
              cloudConsentAtUtc: fixedToday.toUtc(),
              hasApiKey: true,
            ),
          );

          await tester.pumpWidget(
            _wrapWithFakes(store, HomeScreen(clock: () => fixedToday)),
          );
          await tester.pumpAndSettle();

          expect(find.text('미작성한 일기'), findsNothing);
          expect(find.textContaining('한 번에 작성하기'), findsNothing);

          await tester.pumpWidget(
            _wrapWithFakes(store, CalendarScreen(clock: () => fixedToday)),
          );
          await tester.pumpAndSettle();

          expect(find.text('미작성'), findsNothing);
          expect(find.text('✓ 미작성'), findsNothing);
          expect(
            find.byKey(const ValueKey('pc_calendar_missing_diary_banner')),
            findsNothing,
          );
        }
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
