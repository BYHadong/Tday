import 'dart:convert';
import 'dart:io';

import 'server.dart';

class _FakeCalendarStore {
  _FakeCalendarStore() {
    _seed();
  }

  final List<Map<String, Object?>> calendars = [
    {
      'id': 'primary',
      'summary': '내 기본 캘린더 📅',
      'primary': true,
      'accessRole': 'owner',
    },
    {
      'id': 'work-cal',
      'summary': '업무 캘린더 💼',
      'primary': false,
      'accessRole': 'owner',
    },
  ];

  final Map<String, List<Map<String, Object?>>> eventsByCalendar = {};
  int _seq = 100;

  void _seed() {
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    eventsByCalendar['primary'] = [
      {
        'id': 'gcal-evt-1',
        'etag': '"etag-1"',
        'status': 'confirmed',
        'summary': '팀 주간 스탠드업 ☕',
        'description': '주간 진행상황 공유 및 블로커 점검',
        'location': '강남역 위워크 3층',
        'start': {
          'dateTime': today.add(const Duration(hours: 1)).toIso8601String(),
        },
        'end': {
          'dateTime': today.add(const Duration(hours: 2)).toIso8601String(),
        },
        'updated': now.subtract(const Duration(hours: 2)).toIso8601String(),
      },
      {
        'id': 'gcal-evt-2',
        'etag': '"etag-2"',
        'status': 'confirmed',
        'summary': '창립기념일 휴무 🎉',
        'description': '전사 유급 휴무',
        'start': {'date': _dateStr(today.add(const Duration(days: 2)))},
        'end': {'date': _dateStr(today.add(const Duration(days: 3)))},
        'updated': now.subtract(const Duration(days: 1)).toIso8601String(),
      },
      {
        'id': 'gcal-evt-3_20261222',
        'recurringEventId': 'gcal-evt-3',
        'etag': '"etag-3"',
        'status': 'confirmed',
        'summary': '영어 회화 수업 🗣️',
        'location': '온라인 Zoom',
        'start': {
          'dateTime': today
              .add(const Duration(days: 1, hours: 10))
              .toIso8601String(),
        },
        'end': {
          'dateTime': today
              .add(const Duration(days: 1, hours: 11))
              .toIso8601String(),
        },
        'updated': now.subtract(const Duration(hours: 5)).toIso8601String(),
      },
    ];
    eventsByCalendar['work-cal'] = [
      {
        'id': 'gcal-work-1',
        'etag': '"etag-w1"',
        'status': 'confirmed',
        'summary': 'Q4 릴리스 점검 회의 🚀',
        'location': '본사 대회의실',
        'start': {
          'dateTime': today
              .add(const Duration(days: 3, hours: 5))
              .toIso8601String(),
        },
        'end': {
          'dateTime': today
              .add(const Duration(days: 3, hours: 6))
              .toIso8601String(),
        },
        'updated': now.toIso8601String(),
      },
    ];
  }

  String _dateStr(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String nextId() => 'gcal-evt-${++_seq}';
  String nextEtag() => '"etag-${++_seq}"';
}

final _FakeCalendarStore _store = _FakeCalendarStore();

Future<void> handleFakeCalendar(
  HttpRequest request,
  FakeCloudState state,
) async {
  final path = request.uri.path;

  if (request.method == 'GET' &&
      path == '/googleapis/calendar/v3/users/me/calendarList') {
    sendJson(request.response, HttpStatus.ok, {
      'kind': 'calendar#calendarList',
      'items': _store.calendars,
    });
    return;
  }

  final eventsPrefix = '/googleapis/calendar/v3/calendars/';
  if (path.startsWith(eventsPrefix)) {
    final rest = path.substring(eventsPrefix.length);
    final segments = rest.split('/');
    if (segments.length >= 2 && segments[1] == 'events') {
      final calId = Uri.decodeComponent(segments[0]);
      final list = _store.eventsByCalendar.putIfAbsent(calId, () => []);

      if (segments.length == 2 && request.method == 'GET') {
        sendJson(request.response, HttpStatus.ok, {
          'kind': 'calendar#events',
          'nextSyncToken': 'sync-${DateTime.now().millisecondsSinceEpoch}',
          'items': list,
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
          'status': 'confirmed',
          'updated': nowIso,
        };
        list.add(created);
        sendJson(request.response, HttpStatus.ok, created);
        return;
      }

      if (segments.length == 3) {
        final eventId = Uri.decodeComponent(segments[2]);
        final idx = list.indexWhere((e) => e['id'] == eventId);

        if (request.method == 'PATCH' || request.method == 'PUT') {
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          final nowIso = DateTime.now().toUtc().toIso8601String();
          if (idx == -1) {
            sendJson(request.response, HttpStatus.notFound, {
              'error': {'code': 404, 'message': 'Event not found'},
            });
            return;
          }
          final updated = <String, Object?>{
            ...list[idx],
            ...body,
            'id': eventId,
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

  sendNotImplemented(request, 'fake_calendar');
}
