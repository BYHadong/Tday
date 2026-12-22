import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';
import '../cloud_endpoints.dart';

export '../../domain/planning_models.dart' show GoogleCalendarInfo;

class GoogleEventsPage {
  const GoogleEventsPage({required this.events, this.nextSyncToken});

  final List<TodoSchedule> events;
  final String? nextSyncToken;
}

abstract interface class GoogleCalendarService {
  Future<List<GoogleCalendarInfo>> listCalendars();

  Future<GoogleEventsPage> listEvents({
    String calendarId = 'primary',
    DateTime? timeMin,
    DateTime? timeMax,
    String? syncToken,
  });

  Future<TodoSchedule> insertEvent(String calendarId, TodoSchedule schedule);

  Future<TodoSchedule> patchEvent(String calendarId, TodoSchedule schedule);

  Future<void> deleteEvent(String calendarId, String eventId);
}

class HttpGoogleCalendarService implements GoogleCalendarService {
  HttpGoogleCalendarService({required this._client, required this._endpoints});

  final http.Client _client;
  final CloudEndpoints _endpoints;

  String get _base => '${_endpoints.googleApisBase}/calendar/v3';

  @override
  Future<List<GoogleCalendarInfo>> listCalendars() async {
    final uri = Uri.parse('$_base/users/me/calendarList');
    final resp = await _client.get(uri);
    _throwIfError(resp, '캘린더 목록 조회 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return items.map(GoogleCalendarInfo.fromJson).toList();
  }

  @override
  Future<GoogleEventsPage> listEvents({
    String calendarId = 'primary',
    DateTime? timeMin,
    DateTime? timeMax,
    String? syncToken,
  }) async {
    final params = <String, String>{
      'singleEvents': 'true',
      'maxResults': '250',
    };
    if (syncToken != null && syncToken.isNotEmpty) {
      params['syncToken'] = syncToken;
    } else {
      if (timeMin != null) {
        params['timeMin'] = timeMin.toUtc().toIso8601String();
      }
      if (timeMax != null) {
        params['timeMax'] = timeMax.toUtc().toIso8601String();
      }
    }

    final encodedCal = Uri.encodeComponent(calendarId);
    final uri = Uri.parse('$_base/calendars/$encodedCal/events')
        .replace(queryParameters: params);
    final resp = await _client.get(uri);
    _throwIfError(resp, '캘린더 일정 조회 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return GoogleEventsPage(
      events: items.map((e) => eventFromJson(e, calendarId)).toList(),
      nextSyncToken: data['nextSyncToken'] as String?,
    );
  }

  @override
  Future<TodoSchedule> insertEvent(
    String calendarId,
    TodoSchedule schedule,
  ) async {
    final encodedCal = Uri.encodeComponent(calendarId);
    final uri = Uri.parse('$_base/calendars/$encodedCal/events');
    final resp = await _client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(eventToJson(schedule)),
    );
    _throwIfError(resp, '캘린더 일정 추가 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return eventFromJson(data, calendarId).copyWith(id: schedule.id);
  }

  @override
  Future<TodoSchedule> patchEvent(
    String calendarId,
    TodoSchedule schedule,
  ) async {
    final eventId = schedule.externalId;
    if (eventId == null || eventId.isEmpty) {
      return insertEvent(calendarId, schedule);
    }
    final encodedCal = Uri.encodeComponent(calendarId);
    final encodedEvt = Uri.encodeComponent(eventId);
    final uri = Uri.parse('$_base/calendars/$encodedCal/events/$encodedEvt');
    final resp = await _client.patch(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(eventToJson(schedule)),
    );
    _throwIfError(resp, '캘린더 일정 수정 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return eventFromJson(data, calendarId).copyWith(id: schedule.id);
  }

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {
    final encodedCal = Uri.encodeComponent(calendarId);
    final encodedEvt = Uri.encodeComponent(eventId);
    final uri = Uri.parse('$_base/calendars/$encodedCal/events/$encodedEvt');
    final resp = await _client.delete(uri);
    if (resp.statusCode == 404 || resp.statusCode == 410) return;
    _throwIfError(resp, '캘린더 일정 삭제 실패');
  }

  static TodoSchedule eventFromJson(
    Map<String, dynamic> json,
    String calendarId,
  ) {
    final start = json['start'] as Map<String, dynamic>?;
    final end = json['end'] as Map<String, dynamic>?;
    final isAllDay = start != null && start['date'] != null;

    DateTime? parseTime(Map<String, dynamic>? obj) {
      if (obj == null) return null;
      if (obj['dateTime'] != null) {
        return DateTime.parse(obj['dateTime'] as String).toUtc();
      }
      if (obj['date'] != null) {
        return DateTime.parse('${obj['date']}T00:00:00Z');
      }
      return null;
    }

    final extId = json['id'] as String;
    return TodoSchedule(
      id: 'gcal_$extId',
      title: (json['summary'] as String?)?.trim().isNotEmpty == true
          ? json['summary'] as String
          : '(제목 없음)',
      type: TodoType.schedule,
      dueAtUtc: parseTime(start),
      endAtUtc: parseTime(end),
      notes: json['description'] as String?,
      location: json['location'] as String?,
      externalRecurringId: json['recurringEventId'] as String?,
      isAllDay: isAllDay,
      isDeleted: json['status'] == 'cancelled',
      externalSource: 'googleCalendar',
      externalId: extId,
      externalEtag: json['etag'] as String?,
      externalCalendarId: calendarId,
      updatedAtUtc: json['updated'] != null
          ? DateTime.parse(json['updated'] as String).toUtc()
          : null,
    );
  }

  static Map<String, Object?> eventToJson(TodoSchedule s) {
    final startUtc = (s.dueAtUtc ?? DateTime.now().toUtc()).toUtc();
    final endUtc = (s.endAtUtc ?? startUtc.add(const Duration(hours: 1)))
        .toUtc();

    String dateOnly(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    return {
      'summary': s.title,
      if (s.notes != null) 'description': s.notes,
      if (s.location != null) 'location': s.location,
      'start': s.isAllDay
          ? {'date': dateOnly(startUtc)}
          : {'dateTime': startUtc.toIso8601String()},
      'end': s.isAllDay
          ? {
              'date': dateOnly(
                endUtc.isAfter(startUtc)
                    ? endUtc
                    : startUtc.add(const Duration(days: 1)),
              ),
            }
          : {'dateTime': endUtc.toIso8601String()},
    };
  }

  void _throwIfError(http.Response resp, String message) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) return;
    throw GoogleApiException.fromResponse(resp, message);
  }
}

class GoogleApiException implements Exception {
  const GoogleApiException(
    this.statusCode,
    this.message, {
    this.reason,
    this.isScopeInsufficient = false,
    this.isApiDisabled = false,
  });

  final int statusCode;
  final String message;
  final String? reason;
  final bool isScopeInsufficient;
  final bool isApiDisabled;

  bool get isAuthError =>
      statusCode == 401 ||
      isScopeInsufficient ||
      (statusCode == 403 && !isApiDisabled);

  factory GoogleApiException.fromResponse(
    http.Response resp,
    String contextMessage,
  ) {
    String? apiMessage;
    String? primaryReason;
    final reasons = <String>[];

    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, Object?>) {
        final error = decoded['error'];
        if (error is Map<String, Object?>) {
          final msg = error['message'];
          if (msg is String && msg.trim().isNotEmpty) {
            apiMessage = msg.trim();
          }
          final errors = error['errors'];
          if (errors is List) {
            for (final item in errors) {
              if (item is Map<String, Object?> && item['reason'] is String) {
                reasons.add(item['reason']! as String);
              }
            }
          }
          final details = error['details'];
          if (details is List) {
            for (final item in details) {
              if (item is Map<String, Object?> && item['reason'] is String) {
                reasons.add(item['reason']! as String);
              }
            }
          }
        }
      }
    } catch (_) {
      // Non-JSON error body; fall back to status code.
    }

    if (reasons.isNotEmpty) {
      primaryReason = reasons.first;
    }

    final lowerMsg = (apiMessage ?? '').toLowerCase();
    final isScopeInsufficient =
        reasons.contains('ACCESS_TOKEN_SCOPE_INSUFFICIENT') ||
        reasons.contains('insufficientPermissions') ||
        lowerMsg.contains('insufficient authentication scopes');
    final isApiDisabled =
        reasons.contains('SERVICE_DISABLED') ||
        reasons.contains('accessNotConfigured') ||
        lowerMsg.contains('has not been used in project') ||
        lowerMsg.contains('it is disabled');

    final String message;
    if (isScopeInsufficient) {
      message = '$contextMessage: Google 권한 승인이 필요합니다. "권한 허용"을 눌러 승인해 주세요.';
    } else if (isApiDisabled) {
      message =
          '$contextMessage: Google Cloud Console에서 해당 API가 비활성화되어 있습니다. API 라이브러리에서 사용 설정해 주세요.';
    } else if (resp.statusCode == 401) {
      message = '$contextMessage: Google 인증이 만료되었습니다. 다시 연결해 주세요.';
    } else if (apiMessage != null && apiMessage.isNotEmpty) {
      message = '$contextMessage (HTTP ${resp.statusCode}: $apiMessage)';
    } else {
      message = '$contextMessage (HTTP ${resp.statusCode})';
    }

    return GoogleApiException(
      resp.statusCode,
      message,
      reason: primaryReason,
      isScopeInsufficient: isScopeInsufficient,
      isApiDisabled: isApiDisabled,
    );
  }

  @override
  String toString() => message;
}
