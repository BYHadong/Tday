import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/system_models.dart';
import '../data/data.dart';
import 'cloud_llm_client.dart';
import 'local_llm_service.dart';
import 'secret_store.dart';

/// Progress event emitted while an AI generation pipeline runs.
class AiProcessProgress {
  const AiProcessProgress({
    required this.percent,
    required this.stageLabel,
    this.detail,
  });

  /// Integer percentage from 0 to 100.
  final int percent;
  final String stageLabel;
  final String? detail;
}

typedef AiProgressCallback = void Function(AiProcessProgress progress);

/// Result of an [LlmRouter] text generation call, including which engine ran.
class LlmTextResult {
  const LlmTextResult({
    required this.text,
    required this.engineLabel,
    required this.model,
    required this.usedCloud,
    required this.usedFallback,
    this.cloudError,
  });

  final String text;
  final String engineLabel;
  final String model;
  final bool usedCloud;
  final bool usedFallback;
  final String? cloudError;
}

/// Routes LLM calls to BYOK cloud (when enabled + consented + key present),
/// falling back to local Ollama, and finally to a deterministic heuristic.
class LlmRouter {
  LlmRouter({
    required LlmConfig Function() readConfig,
    required SecretStore secretStore,
    required LocalLlmService localLlm,
    required CloudLlmClient cloudLlm,
  }) : _readConfig = readConfig, // ignore: prefer_initializing_formals
       _secretStore = secretStore, // ignore: prefer_initializing_formals
       _localLlm = localLlm, // ignore: prefer_initializing_formals
       _cloudLlm = cloudLlm; // ignore: prefer_initializing_formals

  final LlmConfig Function() _readConfig;
  final SecretStore _secretStore;
  final LocalLlmService _localLlm;
  final CloudLlmClient _cloudLlm;

  /// Human-readable label of the currently configured active engine.
  String activeEngineLabel() {
    final config = _readConfig();
    final provider = CloudLlmProvider.fromId(config.cloudProvider);
    if (config.isCloudReady && provider != null) {
      final model = (config.cloudModel?.trim().isNotEmpty ?? false)
          ? config.cloudModel!.trim()
          : provider.defaultModel;
      return '${provider.displayName} $model';
    }
    return '로컬 ${config.modelName}';
  }

  /// Generates text using Cloud -> Local Ollama -> [heuristicFallback].
  Future<LlmTextResult> generateText({
    required String systemPrompt,
    required String userPrompt,
    required String Function() heuristicFallback,
    double temperature = 0.3,
    int maxTokens = 1024,
    AiProgressCallback? onProgress,
    bool formatJson = false,
  }) async {
    final config = _readConfig();
    final provider = CloudLlmProvider.fromId(config.cloudProvider);
    String? cloudError;

    onProgress?.call(
      const AiProcessProgress(percent: 25, stageLabel: 'AI 모델 연결 중...'),
    );

    if (config.isCloudReady && provider != null) {
      final apiKey = await _secretStore.read(SecretKeys.llmApiKey(provider.id));
      if (apiKey != null && apiKey.trim().isNotEmpty) {
        final model = (config.cloudModel?.trim().isNotEmpty ?? false)
            ? config.cloudModel!.trim()
            : provider.defaultModel;
        Timer? cloudTimer;
        try {
          var currentPct = 45;
          onProgress?.call(
            AiProcessProgress(
              percent: currentPct,
              stageLabel: '${provider.displayName} 생성 중...',
            ),
          );
          if (onProgress != null) {
            cloudTimer = Timer.periodic(const Duration(milliseconds: 350), (_) {
              if (currentPct < 83) {
                currentPct = (currentPct + 3).clamp(45, 83);
                onProgress(
                  AiProcessProgress(
                    percent: currentPct,
                    stageLabel: '${provider.displayName} 생성 중...',
                  ),
                );
              }
            });
          }
          final text = await _cloudLlm.generateText(
            provider: provider,
            apiKey: apiKey,
            model: model,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            temperature: temperature,
            maxTokens: maxTokens,
            jsonMode: formatJson,
          );
          onProgress?.call(
            const AiProcessProgress(percent: 85, stageLabel: '응답 정리 중...'),
          );
          return LlmTextResult(
            text: text,
            engineLabel: '${provider.displayName} $model',
            model: model,
            usedCloud: true,
            usedFallback: false,
          );
        } on CloudLlmException catch (e) {
          cloudError = e.message;
        } catch (_) {
          cloudError = '클라우드 LLM 호출에 실패했습니다.';
        } finally {
          cloudTimer?.cancel();
        }
      }
    }

    try {
      final endpoint = Uri.tryParse(config.endpointUrl);
      onProgress?.call(
        AiProcessProgress(
          percent: 35,
          stageLabel: '로컬 AI(${config.modelName}) 추론 중...',
        ),
      );
      final localText = await _localLlm.generateStructuredText(
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        endpoint: endpoint,
        model: config.modelName,
        formatJson: formatJson,
        temperature: temperature,
        onTokenProgress: (charCount) {
          // Interpolate 35% -> 84% smoothly as NDJSON chunks arrive.
          final ratio = (charCount / (maxTokens * 2.2)).clamp(0.0, 1.0);
          final pct = (35 + ratio * 49).round();
          onProgress?.call(
            AiProcessProgress(
              percent: pct,
              stageLabel: '로컬 AI(${config.modelName}) 작성 중...',
              detail: '$charCount자 생성됨',
            ),
          );
        },
      );
      if (localText.trim().isNotEmpty) {
        onProgress?.call(
          const AiProcessProgress(percent: 88, stageLabel: '응답 정리 중...'),
        );
        return LlmTextResult(
          text: localText.trim(),
          engineLabel: '로컬 ${config.modelName}',
          model: config.modelName,
          usedCloud: false,
          usedFallback: cloudError != null,
          cloudError: cloudError,
        );
      }
    } catch (_) {
      // Fall through to deterministic heuristic.
    }

    onProgress?.call(
      const AiProcessProgress(percent: 82, stageLabel: '오프라인 휴리스틱 분석 적용 중...'),
    );
    return LlmTextResult(
      text: heuristicFallback(),
      engineLabel: '휴리스틱',
      model: 'heuristic',
      usedCloud: false,
      usedFallback: true,
      cloudError: cloudError,
    );
  }

  /// Answers a search query grounded in [retrievedChunks].
  Future<LlmTextResult> answerSearch({
    required String query,
    required List<String> retrievedChunks,
    required String Function() heuristicFallback,
  }) {
    final contextText = retrievedChunks.isEmpty
        ? '기록 없음'
        : retrievedChunks.join('\n- ');
    return generateText(
      systemPrompt:
          '당신은 개인 라이프로그 비서입니다. 제공된 기록만 근거로 한국어로 간결하게 답변하세요. '
          '기록에 없는 사실은 지어내지 마세요.',
      userPrompt: '질문: $query\n\n관련 기록:\n- $contextText',
      heuristicFallback: heuristicFallback,
      temperature: 0.2,
      maxTokens: 512,
    );
  }

  /// Extracts a structured payment/notification candidate.
  Future<LlmExtractionResult> extractNotification(
    String notificationText,
  ) async {
    final config = _readConfig();
    final provider = CloudLlmProvider.fromId(config.cloudProvider);

    if (config.isCloudReady && provider != null) {
      final apiKey = await _secretStore.read(SecretKeys.llmApiKey(provider.id));
      if (apiKey != null && apiKey.trim().isNotEmpty) {
        final model = (config.cloudModel?.trim().isNotEmpty ?? false)
            ? config.cloudModel!.trim()
            : provider.defaultModel;
        try {
          final raw = await _cloudLlm.generateText(
            provider: provider,
            apiKey: apiKey,
            model: model,
            systemPrompt:
                'Extract payment notification JSON with keys: '
                'merchant (string), amountMinor (int), currencyCode (string), '
                'category (string), isCancellation (bool), confidence (number 0..1). '
                'Return JSON only.',
            userPrompt: notificationText,
            temperature: 0.0,
            maxTokens: 256,
            jsonMode: true,
          );
          final cleaned = raw
              .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
              .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
              .trim();
          final decoded = jsonDecode(cleaned);
          if (decoded is Map<String, Object?>) {
            return LlmExtractionResult.fromJsonSafe(decoded);
          }
        } catch (_) {
          // Fall back to local LLM or heuristic.
        }
      }
    }

    try {
      return await _localLlm.extractNotificationJson(
        notificationText: notificationText,
        endpoint: Uri.tryParse(config.endpointUrl),
        model: config.modelName,
      );
    } catch (_) {
      return LlmExtractionResult.fallbackFromNotification(notificationText);
    }
  }
}

/// Riverpod provider for [LlmRouter].
final llmRouterProvider = Provider<LlmRouter>((ref) {
  return LlmRouter(
    readConfig: () => ref.read(tdayStoreProvider).llmConfig,
    secretStore: ref.watch(secretStoreProvider),
    localLlm: createLocalLlmService(),
    cloudLlm: ref.watch(cloudLlmClientProvider),
  );
});
