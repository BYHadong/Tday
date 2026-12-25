import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/llm_router.dart';
import 'package:tday/core/platform/local_llm_service.dart';
import 'package:tday/core/platform/secret_store.dart';

class _FakeLocalLlm implements LocalLlmService {
  _FakeLocalLlm({this.fail = false});
  final bool fail;

  @override
  Future<String> generateRagAnswer({
    required String query,
    required List<String> retrievedChunks,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async {
    if (fail) throw const LocalLlmException('offline');
    return '로컬 응답';
  }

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
    if (fail) throw const LocalLlmException('offline');
    return '로컬 응답';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCloudLlm implements CloudLlmClient {
  _FakeCloudLlm({this.fail = false});
  final bool fail;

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
  }) async {
    if (fail) throw const CloudLlmException('rate limit', isRateLimit: true);
    return '클라우드 응답';
  }

  @override
  Future<List<String>> listModels({
    required CloudLlmProvider provider,
    required String apiKey,
  }) async => ['gpt-4o-mini'];
}

void main() {
  test('LlmRouter routes cloud -> local -> heuristic', () async {
    final secrets = InMemorySecretStore();
    await secrets.write(SecretKeys.llmApiKey('openai'), 'sk-123');

    final cloudConfig = LlmConfig(
      isLocalOnly: false,
      cloudProvider: 'openai',
      cloudModel: 'gpt-4o-mini',
      cloudConsentAtUtc: DateTime.now().toUtc(),
      hasApiKey: true,
    );

    final cloudRouter = LlmRouter(
      readConfig: () => cloudConfig,
      secretStore: secrets,
      localLlm: _FakeLocalLlm(),
      cloudLlm: _FakeCloudLlm(),
    );
    final res1 = await cloudRouter.generateText(
      systemPrompt: 's',
      userPrompt: 'u',
      heuristicFallback: () => '휴리스틱',
    );
    expect(res1.text, '클라우드 응답');
    expect(res1.usedCloud, true);
    expect(res1.engineLabel, 'OpenAI gpt-4o-mini');

    final fallbackToLocal = LlmRouter(
      readConfig: () => cloudConfig,
      secretStore: secrets,
      localLlm: _FakeLocalLlm(),
      cloudLlm: _FakeCloudLlm(fail: true),
    );
    final res2 = await fallbackToLocal.generateText(
      systemPrompt: 's',
      userPrompt: 'u',
      heuristicFallback: () => '휴리스틱',
    );
    expect(res2.text, '로컬 응답');
    expect(res2.usedCloud, false);
    expect(res2.usedFallback, true);

    final fallbackToHeuristic = LlmRouter(
      readConfig: () => cloudConfig,
      secretStore: secrets,
      localLlm: _FakeLocalLlm(fail: true),
      cloudLlm: _FakeCloudLlm(fail: true),
    );
    final res3 = await fallbackToHeuristic.generateText(
      systemPrompt: 's',
      userPrompt: 'u',
      heuristicFallback: () => '휴리스틱',
    );
    expect(res3.text, '휴리스틱');
    expect(res3.engineLabel, '휴리스틱');
  });

  test('DailyDiary round-trip JSON', () {
    final diary = DailyDiary(
      dateKey: '2026-12-20',
      text: '오늘의 일기',
      engine: 'OpenAI gpt-4o-mini',
      model: 'gpt-4o-mini',
      createdAtUtc: DateTime.utc(2026, 12, 20, 12),
      isUserEdited: true,
    );
    final decoded = DailyDiary.fromJson(diary.toJson());
    expect(decoded.dateKey, diary.dateKey);
    expect(decoded.text, diary.text);
    expect(decoded.engine, diary.engine);
    expect(decoded.isUserEdited, true);
  });
}
