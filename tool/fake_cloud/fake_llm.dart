import 'dart:convert';
import 'dart:io';

import 'server.dart';

Future<void> handleFakeLlm(HttpRequest request, FakeCloudState state) async {
  final path = request.uri.path;
  final method = request.method.toUpperCase();

  if (method == 'GET' && path == '/openai/v1/models') {
    sendJson(request.response, HttpStatus.ok, {
      'object': 'list',
      'data': [
        {'id': 'gpt-4o-mini', 'object': 'model'},
        {'id': 'gpt-4o', 'object': 'model'},
      ],
    });
    return;
  }

  if (method == 'GET' && path == '/gemini/v1beta/models') {
    sendJson(request.response, HttpStatus.ok, {
      'models': [
        {'name': 'models/gemini-2.5-flash', 'displayName': 'Gemini 2.5 Flash'},
        {'name': 'models/gemini-2.5-pro', 'displayName': 'Gemini 2.5 Pro'},
      ],
    });
    return;
  }

  if (method == 'GET' && path == '/anthropic/v1/models') {
    sendJson(request.response, HttpStatus.ok, {
      'data': [
        {'id': 'claude-3-5-sonnet-latest', 'type': 'model'},
        {'id': 'claude-3-5-haiku-latest', 'type': 'model'},
      ],
    });
    return;
  }

  final bodyText = await utf8.decoder.bind(request).join();
  final reply = _buildDeterministicReply(bodyText);

  if (method == 'POST' && path == '/openai/v1/chat/completions') {
    sendJson(request.response, HttpStatus.ok, {
      'id': 'chatcmpl-fake',
      'object': 'chat.completion',
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': reply},
          'finish_reason': 'stop',
        },
      ],
    });
    return;
  }

  if (method == 'POST' &&
      path.startsWith('/gemini/v1beta/models/') &&
      path.endsWith(':generateContent')) {
    sendJson(request.response, HttpStatus.ok, {
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {'text': reply},
            ],
          },
          'finishReason': 'STOP',
        },
      ],
    });
    return;
  }

  if (method == 'POST' && path == '/anthropic/v1/messages') {
    sendJson(request.response, HttpStatus.ok, {
      'id': 'msg_fake',
      'type': 'message',
      'role': 'assistant',
      'content': [
        {'type': 'text', 'text': reply},
      ],
    });
    return;
  }

  sendJson(request.response, HttpStatus.notFound, {
    'error': 'Unknown fake_llm route: $method $path',
  });
}

String _buildDeterministicReply(String bodyText) {
  if (bodyText.contains('amountMinor') && bodyText.contains('merchant')) {
    return jsonEncode({
      'merchant': '스타벅스 강남점',
      'amountMinor': 6500,
      'currencyCode': 'KRW',
      'category': 'FOOD',
      'isCancellation': false,
      'confidence': 0.95,
    });
  }
  if (bodyText.contains('일기')) {
    return '오늘은 차분하게 일정을 소화하며 하루를 보냈다.\n\n'
        '계획했던 활동들을 하나씩 마무리했고, 지출 내역도 꼼꼼히 기록했다.\n\n'
        '내일도 오늘처럼 균형 잡힌 하루를 이어가고 싶다.';
  }
  return '기록을 바탕으로 정리한 응답입니다.';
}
