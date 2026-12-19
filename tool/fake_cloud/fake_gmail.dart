import 'dart:io';

import 'server.dart';

class _FakeGmailStore {
  final List<Map<String, Object?>> messages = [
    {
      'id': 'gmail-msg-1',
      'threadId': 'thread-1',
      'snippet': '안녕하세요, 12월 24일 오후 3시에 강남역 스타벅스에서 프로젝트 미팅이 예정되어 있습니다.',
      'payload': {
        'headers': [
          {'name': 'Subject', 'value': '[미팅 안내] 12월 24일 프로젝트 미팅 ☕'},
          {'name': 'From', 'value': '김팀장 <kim@example.com>'},
          {'name': 'Date', 'value': 'Sat, 20 Dec 2026 09:00:00 +0900'},
        ],
      },
    },
    {
      'id': 'gmail-msg-2',
      'threadId': 'thread-2',
      'snippet': '연말 정산 서류 제출 마감 안내입니다. 내일 오후 6시까지 인사팀 포털에 업로드해주세요.',
      'payload': {
        'headers': [
          {'name': 'Subject', 'value': '연말정산 서류 제출 마감 안내 📄'},
          {'name': 'From', 'value': '인사팀 <hr@example.com>'},
          {'name': 'Date', 'value': 'Sat, 20 Dec 2026 10:30:00 +0900'},
        ],
      },
    },
    {
      'id': 'gmail-msg-3',
      'threadId': 'thread-3',
      'snippet': '주간 뉴스레터입니다. 이번 주 AI 트렌드를 확인해보세요.',
      'payload': {
        'headers': [
          {'name': 'Subject', 'value': '주간 AI 뉴스레터 #42'},
          {'name': 'From', 'value': 'Newsletter <news@example.com>'},
          {'name': 'Date', 'value': 'Fri, 19 Dec 2026 08:00:00 +0900'},
        ],
      },
    },
  ];
}

final _FakeGmailStore _store = _FakeGmailStore();

Future<void> handleFakeGmail(HttpRequest request, FakeCloudState state) async {
  final path = request.uri.path;
  final base = '/gmail/gmail/v1/users/me/messages';

  if (request.method == 'GET' && path == base) {
    final maxResults =
        int.tryParse(request.uri.queryParameters['maxResults'] ?? '') ?? 50;
    final list = _store.messages
        .take(maxResults)
        .map((m) => {'id': m['id'], 'threadId': m['threadId']})
        .toList();
    sendJson(request.response, HttpStatus.ok, {
      'messages': list,
      'resultSizeEstimate': list.length,
    });
    return;
  }

  if (request.method == 'GET' && path.startsWith('$base/')) {
    final id = Uri.decodeComponent(path.substring(base.length + 1));
    final msg = _store.messages.cast<Map<String, Object?>?>().firstWhere(
      (m) => m?['id'] == id,
      orElse: () => null,
    );
    if (msg == null) {
      sendJson(request.response, HttpStatus.notFound, {
        'error': {'code': 404, 'message': 'Message not found'},
      });
      return;
    }
    sendJson(request.response, HttpStatus.ok, msg);
    return;
  }

  sendNotImplemented(request, 'fake_gmail');
}
