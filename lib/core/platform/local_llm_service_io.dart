import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'local_llm_service.dart';

LocalLlmService createLocalLlmServiceImpl() => IoLocalLlmService();

/// `dart:io`-backed Ollama client for [LocalLlmService].
class IoLocalLlmService implements LocalLlmService {
  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) {
    return recommendLlmModelForTier(tier);
  }

  @override
  Future<LlmExtractionResult> extractNotificationJson({
    required String notificationText,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    final String raw;
    try {
      raw = await _generate(
        base: base,
        model: model ?? recommendModelForTier(HardwareTier.midGpu).textModel,
        prompt:
            'Extract JSON {merchant, amountMinor, currencyCode, category, isCancellation, confidence} from: $notificationText',
        formatJson: true,
      );
    } on SocketException {
      if (_isLoopback(base.host)) {
        return LlmExtractionResult.fallbackFromNotification(notificationText);
      }
      rethrow;
    } on HttpException {
      if (_isLoopback(base.host)) {
        return LlmExtractionResult.fallbackFromNotification(notificationText);
      }
      rethrow;
    } on TimeoutException {
      if (_isLoopback(base.host)) {
        return LlmExtractionResult.fallbackFromNotification(notificationText);
      }
      rethrow;
    } on LocalLlmException {
      if (_isLoopback(base.host)) {
        return LlmExtractionResult.fallbackFromNotification(notificationText);
      }
      rethrow;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return LlmExtractionResult.fromJsonSafe(decoded);
      }
    } on FormatException {
      // Fall through to low-confidence user review fallback.
    }
    return const LlmExtractionResult(
      merchant: '',
      amountMinor: 0,
      currencyCode: 'KRW',
      category: 'UNCLASSIFIED',
      isCancellation: false,
      confidence: 0.0,
      needsUserReview: true,
    );
  }

  static bool _isLoopback(String host) =>
      host == '127.0.0.1' || host == 'localhost' || host == '::1';

  @override
  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    return _generate(
      base: base,
      model: model ?? recommendModelForTier(HardwareTier.midGpu).textModel,
      prompt: 'Summarize space x time x spending:\n${contextItems.join('\n')}',
      formatJson: false,
    );
  }

  @override
  Future<String> generateRagAnswer({
    required String query,
    required List<String> retrievedChunks,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    return _generate(
      base: base,
      model: model ?? recommendModelForTier(HardwareTier.midGpu).textModel,
      prompt: 'Query: $query\nContext:\n${retrievedChunks.join('\n')}',
      formatJson: false,
    );
  }

  Future<String> _generate({
    required Uri base,
    required String model,
    required String prompt,
    required bool formatJson,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = base.replace(path: '/api/generate');
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'model': model,
          'prompt': prompt,
          'stream': false,
          if (formatJson) 'format': 'json',
        }),
      );
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw LocalLlmException('Ollama returned HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is Map<String, Object?> && decoded['response'] is String) {
        return decoded['response'] as String;
      }
      return '';
    } finally {
      client.close(force: true);
    }
  }
}
