import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'cloud_endpoints.dart';

/// Supported BYOK cloud LLM providers.
enum CloudLlmProvider {
  openai('openai', 'OpenAI', 'gpt-4o-mini'),
  gemini('gemini', 'Google Gemini', 'gemini-2.5-flash'),
  anthropic('anthropic', 'Anthropic Claude', 'claude-3-5-sonnet-latest');

  const CloudLlmProvider(this.id, this.displayName, this.defaultModel);

  final String id;
  final String displayName;
  final String defaultModel;

  List<String> get presetModels => switch (this) {
    CloudLlmProvider.openai => const [
      'gpt-4o-mini',
      'gpt-4o',
      'gpt-4.1',
      'gpt-4.1-mini',
      'gpt-4.1-nano',
      'o4-mini',
    ],
    CloudLlmProvider.gemini => const [
      'gemini-2.5-flash',
      'gemini-2.5-pro',
      'gemini-2.0-flash',
      'gemini-2.0-flash-lite',
    ],
    CloudLlmProvider.anthropic => const [
      'claude-sonnet-4-20250514',
      'claude-3-7-sonnet-latest',
      'claude-3-5-sonnet-latest',
      'claude-3-5-haiku-latest',
    ],
  };

  static CloudLlmProvider? fromId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final p in values) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Error thrown by [CloudLlmClient] with user-friendly Korean messages.
class CloudLlmException implements Exception {
  const CloudLlmException(
    this.message, {
    this.statusCode,
    this.isAuthError = false,
    this.isRateLimit = false,
    this.isTimeout = false,
  });

  final String message;
  final int? statusCode;
  final bool isAuthError;
  final bool isRateLimit;
  final bool isTimeout;

  @override
  String toString() => 'CloudLlmException($statusCode): $message';
}

/// Client for BYOK cloud LLM providers (OpenAI, Gemini, Anthropic).
abstract interface class CloudLlmClient {
  Future<List<String>> listModels({
    required CloudLlmProvider provider,
    required String apiKey,
  });

  Future<String> generateText({
    required CloudLlmProvider provider,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userPrompt,
    double temperature = 0.3,
    int maxTokens = 1024,
    bool jsonMode = false,
  });
}

/// Riverpod provider for [CloudLlmClient].
final cloudLlmClientProvider = Provider<CloudLlmClient>(
  (ref) => HttpCloudLlmClient(endpoints: ref.watch(cloudEndpointsProvider)),
);

/// HTTP implementation of [CloudLlmClient] using [CloudEndpoints].
class HttpCloudLlmClient implements CloudLlmClient {
  HttpCloudLlmClient({
    required CloudEndpoints endpoints,
    http.Client? httpClient,
    Duration? modelsTimeout,
    Duration? generateTimeout,
  }) : _endpoints = endpoints, // ignore: prefer_initializing_formals
       _http = httpClient ?? http.Client(),
       _modelsTimeout = modelsTimeout ?? const Duration(seconds: 20),
       _generateTimeout = generateTimeout ?? const Duration(seconds: 45);

  final CloudEndpoints _endpoints;
  final http.Client _http;
  final Duration _modelsTimeout;
  final Duration _generateTimeout;

  static const String _anthropicVersion = '2023-06-01';

  @override
  Future<List<String>> listModels({
    required CloudLlmProvider provider,
    required String apiKey,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const CloudLlmException('API 키를 입력해 주세요.', isAuthError: true);
    }

    final Uri uri;
    final Map<String, String> headers;
    switch (provider) {
      case CloudLlmProvider.openai:
        uri = Uri.parse('${_endpoints.openAiBase}/v1/models');
        headers = {'Authorization': 'Bearer $trimmedKey'};
      case CloudLlmProvider.gemini:
        uri = Uri.parse('${_endpoints.geminiBase}/v1beta/models');
        headers = {'x-goog-api-key': trimmedKey};
      case CloudLlmProvider.anthropic:
        uri = Uri.parse('${_endpoints.anthropicBase}/v1/models');
        headers = {
          'x-api-key': trimmedKey,
          'anthropic-version': _anthropicVersion,
        };
    }

    final response = await _sendWithTimeout(
      () => _http.get(uri, headers: headers),
      _modelsTimeout,
    );
    _throwIfError(response);

    final decoded = _decodeJsonMap(response.body);
    switch (provider) {
      case CloudLlmProvider.openai:
      case CloudLlmProvider.anthropic:
        final data = decoded['data'];
        if (data is! List) return const [];
        return data
            .whereType<Map<String, Object?>>()
            .map((e) => e['id'])
            .whereType<String>()
            .where((id) => id.isNotEmpty)
            .toList(growable: false);
      case CloudLlmProvider.gemini:
        final models = decoded['models'];
        if (models is! List) return const [];
        return models
            .whereType<Map<String, Object?>>()
            .map((e) => e['name'])
            .whereType<String>()
            .map(
              (name) => name.startsWith('models/')
                  ? name.substring('models/'.length)
                  : name,
            )
            .where((id) => id.isNotEmpty)
            .toList(growable: false);
    }
  }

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
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const CloudLlmException('API 키가 설정되어 있지 않습니다.', isAuthError: true);
    }
    final targetModel = model.trim().isEmpty
        ? provider.defaultModel
        : model.trim();

    final effectiveSystemPrompt =
        jsonMode && provider == CloudLlmProvider.anthropic
        ? '$systemPrompt\n\n중요: 마크다운 코드 펜스(```)나 부연 설명 없이 유효한 JSON만 출력하세요.'
        : systemPrompt;

    final Uri uri;
    final Map<String, String> headers;
    final Map<String, Object?> payload;

    switch (provider) {
      case CloudLlmProvider.openai:
        uri = Uri.parse('${_endpoints.openAiBase}/v1/chat/completions');
        headers = {
          'Authorization': 'Bearer $trimmedKey',
          'Content-Type': 'application/json',
        };
        payload = {
          'model': targetModel,
          'messages': [
            {'role': 'system', 'content': effectiveSystemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
          'temperature': temperature,
          'max_tokens': maxTokens,
          if (jsonMode) 'response_format': {'type': 'json_object'},
        };
      case CloudLlmProvider.gemini:
        uri = Uri.parse(
          '${_endpoints.geminiBase}/v1beta/models/$targetModel:generateContent',
        );
        headers = {
          'x-goog-api-key': trimmedKey,
          'Content-Type': 'application/json',
        };
        payload = {
          'systemInstruction': {
            'parts': [
              {'text': effectiveSystemPrompt},
            ],
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': userPrompt},
              ],
            },
          ],
          'generationConfig': {
            'temperature': temperature,
            'maxOutputTokens': maxTokens,
            if (jsonMode) 'responseMimeType': 'application/json',
          },
        };
      case CloudLlmProvider.anthropic:
        uri = Uri.parse('${_endpoints.anthropicBase}/v1/messages');
        headers = {
          'x-api-key': trimmedKey,
          'anthropic-version': _anthropicVersion,
          'Content-Type': 'application/json',
        };
        payload = {
          'model': targetModel,
          'max_tokens': maxTokens,
          'system': effectiveSystemPrompt,
          'messages': [
            {'role': 'user', 'content': userPrompt},
          ],
        };
    }

    final response = await _sendWithTimeout(
      () => _http.post(uri, headers: headers, body: jsonEncode(payload)),
      _generateTimeout,
    );
    _throwIfError(response);

    final decoded = _decodeJsonMap(response.body);
    final rawText = _extractText(provider, decoded);
    if (rawText == null || rawText.trim().isEmpty) {
      throw const CloudLlmException('클라우드 LLM 응답이 비어 있습니다.');
    }
    return jsonMode ? extractJsonPayload(rawText) : rawText.trim();
  }

  /// Strips optional markdown code fences and extracts the outermost JSON
  /// object or array from an LLM response string.
  static String extractJsonPayload(String raw) {
    final trimmed = raw.trim();
    final fenceMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final candidate = fenceMatch != null
        ? fenceMatch.group(1)!.trim()
        : trimmed;
    final objStart = candidate.indexOf('{');
    final arrStart = candidate.indexOf('[');
    if (objStart == -1 && arrStart == -1) return candidate;
    final useArray = arrStart != -1 && (objStart == -1 || arrStart < objStart);
    final start = useArray ? arrStart : objStart;
    final end = candidate.lastIndexOf(useArray ? ']' : '}');
    if (end > start) {
      return candidate.substring(start, end + 1).trim();
    }
    return candidate;
  }

  Future<http.Response> _sendWithTimeout(
    Future<http.Response> Function() request,
    Duration timeout,
  ) async {
    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw const CloudLlmException(
        '클라우드 LLM 요청 시간이 초과되었습니다.',
        isTimeout: true,
      );
    } on CloudLlmException {
      rethrow;
    } on Exception {
      throw const CloudLlmException('클라우드 LLM 서버에 연결할 수 없습니다.');
    }
  }

  void _throwIfError(http.Response response) {
    final code = response.statusCode;
    if (code >= 200 && code < 300) return;
    if (code == 401 || code == 403) {
      throw CloudLlmException(
        'API 키가 올바르지 않거나 권한이 없습니다. ($code)',
        statusCode: code,
        isAuthError: true,
      );
    }
    if (code == 429) {
      throw CloudLlmException(
        '요청 한도(429)를 초과했습니다. 잠시 후 다시 시도해 주세요.',
        statusCode: code,
        isRateLimit: true,
      );
    }
    if (code >= 500) {
      throw CloudLlmException(
        '클라우드 LLM 서버 오류($code)가 발생했습니다.',
        statusCode: code,
      );
    }
    throw CloudLlmException(
      '클라우드 LLM 요청에 실패했습니다. (HTTP $code)',
      statusCode: code,
    );
  }

  Map<String, Object?> _decodeJsonMap(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, Object?>) return decoded;
      throw const CloudLlmException('클라우드 LLM 응답 형식이 올바르지 않습니다.');
    } on FormatException {
      throw const CloudLlmException('클라우드 LLM 응답을 해석할 수 없습니다.');
    }
  }

  String? _extractText(CloudLlmProvider provider, Map<String, Object?> json) {
    switch (provider) {
      case CloudLlmProvider.openai:
        final choices = json['choices'];
        if (choices is! List || choices.isEmpty) return null;
        final first = choices.first;
        if (first is! Map<String, Object?>) return null;
        final msg = first['message'];
        if (msg is! Map<String, Object?>) return null;
        return msg['content'] as String?;
      case CloudLlmProvider.gemini:
        final candidates = json['candidates'];
        if (candidates is! List || candidates.isEmpty) return null;
        final first = candidates.first;
        if (first is! Map<String, Object?>) return null;
        final content = first['content'];
        if (content is! Map<String, Object?>) return null;
        final parts = content['parts'];
        if (parts is! List || parts.isEmpty) return null;
        final part0 = parts.first;
        if (part0 is! Map<String, Object?>) return null;
        return part0['text'] as String?;
      case CloudLlmProvider.anthropic:
        final content = json['content'];
        if (content is! List || content.isEmpty) return null;
        final first = content.first;
        if (first is! Map<String, Object?>) return null;
        return first['text'] as String?;
    }
  }
}
