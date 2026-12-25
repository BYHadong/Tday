import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/llm_router.dart';
import 'package:tday/core/platform/local_llm_service.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/features/timeline/data/timeline_ai_generator.dart';

class _CapturingLocalLlm implements LocalLlmService {
  _CapturingLocalLlm(this.responseJson);
  final String responseJson;
  String? capturedUserPrompt;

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
  }) async {
    capturedUserPrompt = userPrompt;
    return responseJson;
  }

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

void main() {
  test('TimelineAiGenerator discards aiDraft overlapping confirmed cat_sleep and passes Tier 1/2 read-only context', () async {
    final now = DateTime.utc(2026, 12, 25, 4, 0);
    final store = TdayStore(clock: () => now, seed: false);

    // Confirmed sleep block 00:00~07:00
    store.upsertActivity(
      ActivityBlock(
        id: 'sleep_confirmed',
        title: '수면',
        startUtc: DateTime(2026, 12, 25, 0, 0).toUtc(),
        endUtc: DateTime(2026, 12, 25, 7, 0).toUtc(),
        categoryId: 'cat_sleep',
        sourceVersion: SourceVersion.userEdited,
        updatedAtUtc: now,
      ),
    );
    // Unconfirmed afternoon nap candidate from Health Connect (Tier 1)
    store.ingestSleepCandidates([
      SleepCandidate(
        id: 'sleep_hc_nap',
        startUtc: DateTime(2026, 12, 25, 13, 0).toUtc(),
        endUtc: DateTime(2026, 12, 25, 14, 0).toUtc(),
        source: SleepSource.healthConnect,
        confidence: 0.95,
      ),
    ]);
    store.upsertVoiceTranscript(
      VoiceTranscriptSegment(
        id: 'seg_1',
        chunkId: 'c1',
        dateKey: '2026-12-25',
        startedAtUtc: DateTime(2026, 12, 25, 10, 0).toUtc(),
        endedAtUtc: DateTime(2026, 12, 25, 11, 0).toUtc(),
        startOffsetMs: 0,
        endOffsetMs: 60000,
        text: '오전 개발 작업',
        updatedAtUtc: now,
      ),
    );

    final aiJson = jsonEncode({
      'activities': [
        {
          'title': '잘못 겹친 AI 블록',
          'start': '06:00',
          'end': '08:00',
          'categoryId': 'cat_work',
        },
        {
          'title': '오전 개발 작업',
          'start': '10:00',
          'end': '11:00',
          'categoryId': 'cat_work',
        },
      ],
    });
    final fakeLlm = _CapturingLocalLlm(aiJson);
    final router = LlmRouter(
      readConfig: () => const LlmConfig(modelName: 'gemma4:e4b'),
      secretStore: InMemorySecretStore(),
      localLlm: fakeLlm,
      cloudLlm: _NoopCloudLlm(),
    );

    final res = await TimelineAiGenerator(
      router: router,
      clock: () => now,
    ).generateForDate(store: store, localDate: DateTime(2026, 12, 25));

    expect(res.createdCount, 1);
    expect(res.skippedUserEditedCount, 1);
    expect(store.activities.any((a) => a.title == '잘못 겹친 AI 블록'), isFalse);
    expect(store.activities.any((a) => a.id == 'sleep_confirmed'), isTrue);
    expect(fakeLlm.capturedUserPrompt, contains('감지된 수면 구간'));
    expect(fakeLlm.capturedUserPrompt, contains('Health Connect'));
    // Unconfirmed nap candidate must NOT be auto-saved as a block.
    expect(
      store.pendingSleepCandidates.any((c) => c.id == 'sleep_hc_nap'),
      isTrue,
    );
  });
}
