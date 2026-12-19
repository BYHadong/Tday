import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tday/core/platform/cloud_endpoints.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';

void main() {
  const endpoints = CloudEndpoints.production();

  group('HttpCloudLlmClient', () {
    test('OpenAI listModels and generateText', () async {
      final mock = MockClient((req) async {
        if (req.url.path == '/v1/models') {
          expect(req.headers['Authorization'], 'Bearer sk-test');
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'gpt-4o-mini'},
                {'id': 'gpt-4o'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/v1/chat/completions') {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '안녕하세요!'},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not found', 404);
      });

      final client = HttpCloudLlmClient(endpoints: endpoints, httpClient: mock);
      final models = await client.listModels(
        provider: CloudLlmProvider.openai,
        apiKey: 'sk-test',
      );
      expect(models, ['gpt-4o-mini', 'gpt-4o']);

      final text = await client.generateText(
        provider: CloudLlmProvider.openai,
        apiKey: 'sk-test',
        model: 'gpt-4o-mini',
        systemPrompt: 'sys',
        userPrompt: 'usr',
      );
      expect(text, '안녕하세요!');
    });

    test('Gemini listModels and generateText', () async {
      final mock = MockClient((req) async {
        expect(req.headers['x-goog-api-key'], 'gem-key');
        if (req.url.path == '/v1beta/models') {
          return http.Response(
            jsonEncode({
              'models': [
                {'name': 'models/gemini-2.5-flash'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': '제미나이 응답'},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final client = HttpCloudLlmClient(endpoints: endpoints, httpClient: mock);
      final models = await client.listModels(
        provider: CloudLlmProvider.gemini,
        apiKey: 'gem-key',
      );
      expect(models, ['gemini-2.5-flash']);

      final text = await client.generateText(
        provider: CloudLlmProvider.gemini,
        apiKey: 'gem-key',
        model: 'gemini-2.5-flash',
        systemPrompt: 'sys',
        userPrompt: 'usr',
      );
      expect(text, '제미나이 응답');
    });

    test('Anthropic maps 401 and 429 to Korean CloudLlmException', () async {
      var code = 401;
      final mock = MockClient((req) async {
        expect(req.headers['x-api-key'], 'ant-key');
        expect(req.headers['anthropic-version'], '2023-06-01');
        return http.Response('error', code);
      });

      final client = HttpCloudLlmClient(endpoints: endpoints, httpClient: mock);
      await expectLater(
        () => client.listModels(
          provider: CloudLlmProvider.anthropic,
          apiKey: 'ant-key',
        ),
        throwsA(
          isA<CloudLlmException>()
              .having((e) => e.isAuthError, 'isAuthError', true)
              .having((e) => e.statusCode, 'statusCode', 401),
        ),
      );

      code = 429;
      await expectLater(
        () => client.generateText(
          provider: CloudLlmProvider.anthropic,
          apiKey: 'ant-key',
          model: 'claude-3-5-sonnet-latest',
          systemPrompt: 'sys',
          userPrompt: 'usr',
        ),
        throwsA(
          isA<CloudLlmException>()
              .having((e) => e.isRateLimit, 'isRateLimit', true)
              .having((e) => e.statusCode, 'statusCode', 429),
        ),
      );
    });
  });
}
