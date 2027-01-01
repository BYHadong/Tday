import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/llm_router.dart';
import 'package:tday/core/platform/local_llm_service.dart';
import 'package:tday/core/platform/pc_collector_bridge.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/core/services/diary_generator.dart';
import 'package:tday/core/services/missing_diary_scanner.dart';
import 'package:tday/core/utils/time_split.dart';

class _FakePcBridge implements PcCollectorBridge {
  _FakePcBridge({this.powerEvents = const [], this.drainedSessions = const []});

  final List<DeviceActivitySession> powerEvents;
  final List<DeviceActivitySession> drainedSessions;
  int queryPowerCalls = 0;

  @override
  Future<bool> configure({
    required bool trackingEnabled,
    required bool minimizeToTrayOnClose,
    required List<String> excludedExecutables,
  }) async => true;

  @override
  Future<List<DeviceActivitySession>> drainPcActivitySessions() async =>
      drainedSessions;

  @override
  Future<bool> isLaunchAtStartupEnabled() async => false;

  @override
  Stream<bool> get onTrackingToggledFromTray => const Stream.empty();

  @override
  Future<List<DeviceActivitySession>> queryPowerEvents({
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    queryPowerCalls += 1;
    return powerEvents;
  }

  @override
  Future<List<({String title, int visitTimeUtcMs})>> queryTempChromiumHistory({
    required String tempDbPath,
    required int startUtcMs,
    required int endUtcMs,
  }) async => const [];

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async => true;
}

class _NoopLocalLlm implements LocalLlmService {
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
  }) async => '';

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
  }) async => '';

  @override
  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => '';

  @override
  Future<List<String>> listInstalledModels({Uri? endpoint}) async => const [];

  @override
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint}) =>
      const Stream.empty();

  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) =>
      recommendLlmModelForTier(tier);
}

class _NoopCloudLlm implements CloudLlmClient {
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

class _CapturingLlmRouter extends LlmRouter {
  _CapturingLlmRouter({this.replyText})
    : super(
        readConfig: () => const LlmConfig(),
        secretStore: InMemorySecretStore(),
        localLlm: _NoopLocalLlm(),
        cloudLlm: _NoopCloudLlm(),
      );

  final String? replyText;
  String? lastUserPrompt;

  @override
  Future<LlmTextResult> generateText({
    required String systemPrompt,
    required String userPrompt,
    required String Function() heuristicFallback,
    double temperature = 0.2,
    int maxTokens = 512,
    AiProgressCallback? onProgress,
    bool formatJson = false,
  }) async {
    lastUserPrompt = userPrompt;
    if (replyText == null) {
      return LlmTextResult(
        text: heuristicFallback(),
        engineLabel: '규칙 기반',
        model: 'heuristic',
        usedCloud: false,
        usedFallback: true,
      );
    }
    return LlmTextResult(
      text: replyText!,
      engineLabel: '로컬 LLM',
      model: 'fake-model',
      usedCloud: false,
      usedFallback: false,
    );
  }
}

void main() {
  final day1 = DateTime(2026, 12, 29);
  final day2 = DateTime(2026, 12, 30);
  final day3 = DateTime(2026, 12, 31);
  final today = DateTime(2027, 1, 1);

  DeviceActivitySession makeSession({
    required DateTime startLocal,
    required DateTime endLocal,
    required DevicePlatform platform,
    required ActivitySessionKind kind,
    required String appId,
    required String appLabel,
    String? detailTitle,
  }) {
    final s = startLocal.toUtc();
    final e = endLocal.toUtc();
    return DeviceActivitySession(
      id: DeviceActivitySession.buildDeterministicId(
        devicePlatform: platform,
        kind: kind,
        appId: appId,
        startedAtUtc: s,
      ),
      devicePlatform: platform,
      kind: kind,
      appId: appId,
      appLabel: appLabel,
      detailTitle: detailTitle,
      startedAtUtc: s,
      endedAtUtc: e,
      updatedAtUtc: e,
    );
  }

  test('buildDaySummary includes Windows PC logs, mobile logs, and sleep candidates', () {
    final store = TdayStore(clock: () => today.toUtc(), seed: false);
    store.upsertDeviceActivitySessions([
      makeSession(
        startLocal: DateTime(2026, 12, 30, 8, 50),
        endLocal: DateTime(2026, 12, 30, 8, 50),
        platform: DevicePlatform.windows,
        kind: ActivitySessionKind.powerState,
        appId: 'windows_power',
        appLabel: 'PC 켜짐',
      ),
      makeSession(
        startLocal: DateTime(2026, 12, 30, 9, 0),
        endLocal: DateTime(2026, 12, 30, 11, 0),
        platform: DevicePlatform.windows,
        kind: ActivitySessionKind.windowFocus,
        appId: 'Code.exe',
        appLabel: 'VS Code',
        detailTitle: 'tday_app.dart',
      ),
      makeSession(
        startLocal: DateTime(2026, 12, 30, 12, 0),
        endLocal: DateTime(2026, 12, 30, 12, 30),
        platform: DevicePlatform.android,
        kind: ActivitySessionKind.appUsage,
        appId: 'com.google.android.youtube',
        appLabel: 'YouTube',
      ),
    ]);
    store.ingestSleepCandidates([
      SleepCandidate(
        id: 'sleep_1',
        startUtc: DateTime(2026, 12, 30, 1, 0).toUtc(),
        endUtc: DateTime(2026, 12, 30, 7, 30).toUtc(),
        source: SleepSource.heuristic,
        confidence: 0.9,
        stagesSummary: '야간 미사용',
      ),
    ]);

    final generator = DiaryGenerator(router: _CapturingLlmRouter());
    final summary = generator.buildDaySummary(store: store, localDate: day2);

    expect(summary, contains('PC 시스템'));
    expect(summary, contains('PC 켜짐'));
    expect(summary, contains('PC 프로그램'));
    expect(summary, contains('VS Code - tday_app.dart'));
    expect(summary, contains('모바일 앱'));
    expect(summary, contains('YouTube'));
    expect(summary, contains('추정 수면'));
  });

  test('generateForDate refreshes PcCollectorBridge telemetry and builds natural Korean fallback', () async {
    final store = TdayStore(clock: () => today.toUtc(), seed: false);
    final bridge = _FakePcBridge(
      powerEvents: [
        makeSession(
          startLocal: DateTime(2026, 12, 31, 9, 5),
          endLocal: DateTime(2026, 12, 31, 9, 5),
          platform: DevicePlatform.windows,
          kind: ActivitySessionKind.powerState,
          appId: 'windows_power',
          appLabel: 'PC 켜짐',
        ),
      ],
      drainedSessions: [
        makeSession(
          startLocal: DateTime(2026, 12, 31, 9, 10),
          endLocal: DateTime(2026, 12, 31, 10, 40),
          platform: DevicePlatform.windows,
          kind: ActivitySessionKind.windowFocus,
          appId: 'Code.exe',
          appLabel: 'VS Code',
        ),
      ],
    );
    final router = _CapturingLlmRouter();
    final generator = DiaryGenerator(
      router: router,
      pcCollectorBridge: bridge,
      clock: () => today.toUtc(),
    );

    final diary = await generator.generateForDate(
      store: store,
      localDate: day3,
    );

    expect(bridge.queryPowerCalls, 1);
    expect(router.lastUserPrompt, contains('VS Code'));
    expect(diary.text, contains('PC를 켜고 하루를 시작했다'));
    expect(diary.text, contains('VS Code(90분)'));
    expect(store.diaryForDate(formatDateKey(day3)), isNotNull);
  });

  test('MissingDiaryScanner and generateBatchForDates detect missing days and preserve user edits', () async {
    final store = TdayStore(clock: () => today.toUtc(), seed: false);
    store.upsertDeviceActivitySessions([
      makeSession(
        startLocal: DateTime(2026, 12, 29, 10, 0),
        endLocal: DateTime(2026, 12, 29, 11, 0),
        platform: DevicePlatform.windows,
        kind: ActivitySessionKind.windowFocus,
        appId: 'Code.exe',
        appLabel: 'VS Code',
      ),
      makeSession(
        startLocal: DateTime(2026, 12, 30, 14, 0),
        endLocal: DateTime(2026, 12, 30, 15, 0),
        platform: DevicePlatform.windows,
        kind: ActivitySessionKind.windowFocus,
        appId: 'chrome.exe',
        appLabel: 'Chrome',
      ),
    ]);
    // day3 already has a user-edited diary and must be skipped in batch.
    store.saveDailyDiary(
      DailyDiary(
        dateKey: formatDateKey(day3),
        text: '직접 쓴 12월 31일 일기',
        engine: '직접 작성',
        model: 'manual',
        createdAtUtc: today.toUtc(),
        isUserEdited: true,
      ),
    );

    final missing = MissingDiaryScanner.scanMissingDays(
      store: store,
      todayLocal: today,
    );
    expect(missing.map((e) => e.dateKey).toList(), [
      formatDateKey(day2),
      formatDateKey(day1),
    ]);

    final missingWithExtra = MissingDiaryScanner.scanMissingDays(
      store: store,
      todayLocal: today,
      extraIncludedDateKeys: {formatDateKey(today)},
    );
    expect(
      missingWithExtra.map((e) => e.dateKey).toList(),
      contains(formatDateKey(today)),
    );

    final generator = DiaryGenerator(
      router: _CapturingLlmRouter(replyText: 'AI가 작성한 일기 본문'),
      pcCollectorBridge: _FakePcBridge(),
      clock: () => today.toUtc(),
    );
    final res = await generator.generateBatchForDates(
      store: store,
      dates: [day1, day2, day3],
    );

    expect(res.generatedDateKeys, [formatDateKey(day1), formatDateKey(day2)]);
    expect(res.skippedUserEditedDateKeys, [formatDateKey(day3)]);
    expect(store.diaryForDate(formatDateKey(day3))?.text, '직접 쓴 12월 31일 일기');
    expect(store.diaryForDate(formatDateKey(day1))?.text, 'AI가 작성한 일기 본문');
    expect(store.diaryForDate(formatDateKey(day2))?.text, 'AI가 작성한 일기 본문');
  });
}
