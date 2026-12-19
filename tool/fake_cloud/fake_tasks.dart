import 'dart:convert';
import 'dart:io';

import 'server.dart';

class _FakeTasksStore {
  _FakeTasksStore() {
    _seed();
  }

  final List<Map<String, Object?>> taskLists = [
    {'id': '@default', 'title': '내 할 일 ✅'},
    {'id': 'shopping', 'title': '장보기 🛒'},
  ];

  final Map<String, List<Map<String, Object?>>> tasksByList = {};
  int _seq = 200;

  void _seed() {
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    tasksByList['@default'] = [
      {
        'id': 'gtask-1',
        'etag': '"tetag-1"',
        'title': '세금계산서 발행하기 🧾',
        'notes': '거래처 A 월말 정산',
        'status': 'needsAction',
        'due': today.add(const Duration(days: 1)).toIso8601String(),
        'updated': now.subtract(const Duration(hours: 3)).toIso8601String(),
      },
      {
        'id': 'gtask-2',
        'etag': '"tetag-2"',
        'title': '영양제 주문 완료 💊',
        'status': 'completed',
        'completed': now.subtract(const Duration(hours: 1)).toIso8601String(),
        'due': today.toIso8601String(),
        'updated': now.subtract(const Duration(hours: 1)).toIso8601String(),
      },
    ];
    tasksByList['shopping'] = [
      {
        'id': 'gtask-3',
        'etag': '"tetag-3"',
        'title': '우유 & 계란 사기 🥛',
        'status': 'needsAction',
        'due': today.toIso8601String(),
        'updated': now.toIso8601String(),
      },
    ];
  }

  String nextId() => 'gtask-${++_seq}';
  String nextEtag() => '"tetag-${++_seq}"';
}

final _FakeTasksStore _store = _FakeTasksStore();

Future<void> handleFakeTasks(HttpRequest request, FakeCloudState state) async {
  final path = request.uri.path;

  if (request.method == 'GET' &&
      path == '/googleapis/tasks/v1/users/@me/lists') {
    sendJson(request.response, HttpStatus.ok, {
      'kind': 'tasks#taskLists',
      'items': _store.taskLists,
    });
    return;
  }

  final listsPrefix = '/googleapis/tasks/v1/lists/';
  if (path.startsWith(listsPrefix)) {
    final rest = path.substring(listsPrefix.length);
    final segments = rest.split('/');
    if (segments.length >= 2 && segments[1] == 'tasks') {
      final listId = Uri.decodeComponent(segments[0]);
      final list = _store.tasksByList.putIfAbsent(listId, () => []);

      if (segments.length == 2 && request.method == 'GET') {
        final showCompleted =
            request.uri.queryParameters['showCompleted'] != 'false';
        final items = showCompleted
            ? list
            : list.where((t) => t['status'] != 'completed').toList();
        sendJson(request.response, HttpStatus.ok, {
          'kind': 'tasks#tasks',
          'items': items,
        });
        return;
      }

      if (segments.length == 2 && request.method == 'POST') {
        final body = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        final nowIso = DateTime.now().toUtc().toIso8601String();
        final created = <String, Object?>{
          ...body,
          'id': body['id'] ?? _store.nextId(),
          'etag': _store.nextEtag(),
          'status': body['status'] ?? 'needsAction',
          'updated': nowIso,
        };
        list.add(created);
        sendJson(request.response, HttpStatus.ok, created);
        return;
      }

      if (segments.length == 3) {
        final taskId = Uri.decodeComponent(segments[2]);
        final idx = list.indexWhere((t) => t['id'] == taskId);

        if (request.method == 'PATCH' || request.method == 'PUT') {
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          final nowIso = DateTime.now().toUtc().toIso8601String();
          if (idx == -1) {
            sendJson(request.response, HttpStatus.notFound, {
              'error': {'code': 404, 'message': 'Task not found'},
            });
            return;
          }
          final updated = <String, Object?>{
            ...list[idx],
            ...body,
            'id': taskId,
            'etag': _store.nextEtag(),
            'updated': nowIso,
          };
          list[idx] = updated;
          sendJson(request.response, HttpStatus.ok, updated);
          return;
        }

        if (request.method == 'DELETE') {
          if (idx != -1) {
            list.removeAt(idx);
          }
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
          return;
        }
      }
    }
  }

  sendNotImplemented(request, 'fake_tasks');
}
