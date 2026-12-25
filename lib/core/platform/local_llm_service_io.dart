import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'hardware_probe_io.dart';
import 'local_llm_service.dart';

LocalLlmService createLocalLlmServiceImpl() => IoLocalLlmService();

/// `dart:io`-backed Ollama client for [LocalLlmService].
class IoLocalLlmService implements LocalLlmService {
  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) {
    return recommendLlmModelForTier(tier);
  }

  static const Duration _connectTimeout = Duration(seconds: 5);

  @override
  Future<List<String>> listInstalledModels({Uri? endpoint}) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    try {
      final request = await client.getUrl(base.replace(path: '/api/tags'));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode != HttpStatus.ok) {
        throw LocalLlmException('Ollama returned HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(body);
      final models = decoded is Map<String, Object?> ? decoded['models'] : null;
      if (models is! List) return const [];
      return [
        for (final m in models.whereType<Map<String, Object?>>())
          if (m['name'] case final String name) name,
      ];
    } on SocketException {
      throw const LocalLlmException('Ollama is not running');
    } on FormatException {
      throw const LocalLlmException('Unexpected Ollama reply');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint}) async* {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    try {
      final request = await client.postUrl(base.replace(path: '/api/pull'));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'model': tag, 'stream': true}));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw LocalLlmException('Ollama returned HTTP ${response.statusCode}');
      }
      final lines = response
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (line.trim().isEmpty) continue;
        final decoded = jsonDecode(line);
        if (decoded is Map<String, Object?>) {
          yield LlmPullProgress.fromJson(decoded);
        }
      }
    } on SocketException {
      throw const LocalLlmException('Ollama is not running');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<HardwareProfile?> detectHardware() => probeHardware();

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
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    final selectedModel =
        model ?? recommendModelForTier(HardwareTier.midGpu).textModel;
    final res = await _generateStructuredStream(
      base: base,
      model: selectedModel,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      formatJson: formatJson,
      temperature: temperature,
      onTokenProgress: onTokenProgress,
    );
    if (res != null) return res;
    if (_isLoopback(base.host)) {
      final installed = await listInstalledModels(endpoint: base);
      if (installed.isNotEmpty && installed.first != selectedModel) {
        final retry = await _generateStructuredStream(
          base: base,
          model: installed.first,
          systemPrompt: systemPrompt,
          userPrompt: userPrompt,
          formatJson: formatJson,
          temperature: temperature,
          onTokenProgress: onTokenProgress,
        );
        if (retry != null) return retry;
      }
    }
    throw LocalLlmException('Ollama model not found: $selectedModel');
  }

  Future<String?> _generateStructuredStream({
    required Uri base,
    required String model,
    required String systemPrompt,
    required String userPrompt,
    required bool formatJson,
    required double temperature,
    void Function(int charCount)? onTokenProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = base.replace(path: '/api/generate');
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'model': model,
          'system': systemPrompt,
          'prompt': userPrompt,
          'stream': true,
          'options': {'temperature': temperature},
          if (formatJson) 'format': 'json',
        }),
      );
      final response = await request.close();
      if (response.statusCode == HttpStatus.notFound) {
        await response.drain<void>();
        return null;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw LocalLlmException('Ollama returned HTTP ${response.statusCode}');
      }
      final buf = StringBuffer();
      final lines = response
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (line.trim().isEmpty) continue;
        try {
          final decoded = jsonDecode(line);
          if (decoded is Map<String, Object?>) {
            final chunk = decoded['response'];
            if (chunk is String && chunk.isNotEmpty) {
              buf.write(chunk);
              onTokenProgress?.call(buf.length);
            }
          }
        } on FormatException {
          // Ignore malformed NDJSON chunk.
        }
      }
      return buf.toString();
    } finally {
      client.close(force: true);
    }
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
