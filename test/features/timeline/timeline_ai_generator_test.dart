import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/llm_router.dart';
import 'package:tday/core/platform/local_llm_service.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/features/timeline/data/timeline_ai_generator.dart';

class _FakeLocalLlm implements LocalLlmService {
  _FakeLocalLlm(this.responseJson);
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
  }) async {
    onTokenProgress?.call(responseJson.length ~/ 2);
    onTokenProgress?.call(responseJson.length);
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

void main() {
  test('TimelineAiGenerator creates aiDraft blocks, emits progress, links payments, preserves userEdited', () async {
    final now = DateTime.utc(2026, 12, 25, 10, 0);
    final store = TdayStore(clock: () => now, seed: false);
    final day = DateTime(2026, 12, 25);

    // User-edited block 09:00~10:00 must stay untouched.
    store.upsertActivity(
      ActivityBlock(
        id: 'user_block',
        title: '직접 작성한 회의',
        startUtc: DateTime(2026, 12, 25, 9, 0).toUtc(),
        endUtc: DateTime(2026, 12, 25, 10, 0).toUtc(),
        categoryId: 'cat_work',
        sourceVersion: SourceVersion.userEdited,
        updatedAtUtc: now,
      ),
    );
    store.upsertVoiceTranscript(
      VoiceTranscriptSegment(
        id: 'seg_1',
        chunkId: 'chunk_1',
        dateKey: '2026-12-25',
        startedAtUtc: DateTime(2026, 12, 25, 12, 0).toUtc(),
        endedAtUtc: DateTime(2026, 12, 25, 13, 0).toUtc(),
        startOffsetMs: 0,
        endOffsetMs: 60000,
        text: '강남역에서 점심 먹고 카페에서 코딩함',
        updatedAtUtc: now,
      ),
    );
    store.upsertPayment(
      PaymentLog(
        id: 'pay_lunch',
        timestampUtc: DateTime(2026, 12, 25, 12, 30).toUtc(),
        amount: 11000,
        merchant: '강남 김치찌개',
        categoryId: 'cat_food',
      ),
    );

    final aiJson = jsonEncode([
      {
        'title': '겹치는 AI 회의',
        'start': '09:15',
        'end': '09:45',
        'categoryId': 'cat_work',
      },
      {
        'title': '점심 식사 및 코딩',
        'start': '12:00',
        'end': '13:30',
        'categoryId': 'cat_food',
        'note': '음성 전사 기반',
        'paymentIds': ['pay_lunch'],
      },
    ]);

    final router = LlmRouter(
      readConfig: () => const LlmConfig(modelName: 'gemma4:e4b'),
      secretStore: InMemorySecretStore(),
      localLlm: _FakeLocalLlm(aiJson),
      cloudLlm: _FakeCloudLlm(),
    );
    final generator = TimelineAiGenerator(router: router, clock: () => now);
    final percents = <int>[];

    final res = await generator.generateForDate(
      store: store,
      localDate: day,
      onProgress: (p) => percents.add(p.percent),
    );

    expect(res.createdCount, 1);
    expect(res.skippedUserEditedCount, 1);
    expect(res.linkedPaymentCount, 1);
    expect(percents.first, lessThan(20));
    expect(percents.last, 100);
    expect(store.activities.any((a) => a.id == 'user_block'), isTrue);
    final aiBlock = store.activities.singleWhere(
      (a) => a.sourceVersion == SourceVersion.aiDraft,
    );
    expect(aiBlock.title, '점심 식사 및 코딩');
    final linkedPay = store.payments.singleWhere((p) => p.id == 'pay_lunch');
    expect(linkedPay.activityBlockId, aiBlock.id);
  });

  test(
    'TimelineAiGenerator parses Ollama {"activities": [...]} wrapper JSON',
    () async {
      final now = DateTime.utc(2026, 12, 25, 10, 0);
      final store = TdayStore(clock: () => now, seed: false);
      store.upsertVoiceTranscript(
        VoiceTranscriptSegment(
          id: 'seg_wrap',
          chunkId: 'chunk_wrap',
          dateKey: '2026-12-25',
          startedAtUtc: DateTime(2026, 12, 25, 10, 0).toUtc(),
          endedAtUtc: DateTime(2026, 12, 25, 12, 0).toUtc(),
          startOffsetMs: 0,
          endOffsetMs: 60000,
          text: 'Tday LIVE 개발 회의',
          updatedAtUtc: now,
        ),
      );
      final wrappedJson = jsonEncode({
        'activities': [
          {
            'title': 'Tday LIVE 개발 회의',
            'start': '10:00',
            'end': '12:00',
            'categoryId': 'cat_work',
            'note': '',
            'paymentIds': [],
          },
          {
            'title': '강남역 점심 식사',
            'start': '13:00',
            'end': '14:00',
            'categoryId': 'cat_food',
            'note': '강남역',
            'paymentIds': [],
          },
        ],
      });
      final router = LlmRouter(
        readConfig: () => const LlmConfig(modelName: 'gemma4:e4b'),
        secretStore: InMemorySecretStore(),
        localLlm: _FakeLocalLlm(wrappedJson),
        cloudLlm: _FakeCloudLlm(),
      );
      final res = await TimelineAiGenerator(
        router: router,
        clock: () => now,
      ).generateForDate(store: store, localDate: DateTime(2026, 12, 25));
      expect(res.createdCount, 2);
      expect(
        store.activities.map((a) => a.title).toList(),
        containsAll(['Tday LIVE 개발 회의', '강남역 점심 식사']),
      );
    },
  );
}
