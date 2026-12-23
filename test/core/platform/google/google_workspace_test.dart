import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_endpoints.dart';
import 'package:tday/core/platform/google/gmail_suggestion_service.dart';
import 'package:tday/core/platform/google/google_calendar_service.dart';
import 'package:tday/core/platform/google/google_sync_controller.dart';
import 'package:tday/core/platform/google/google_tasks_service.dart';
import 'package:tday/core/platform/oauth/oauth_session.dart';

import '../../../helpers/fake_oauth_session.dart';

OAuthSession _signedInGoogle() => FakeOAuthSession(
  provider: OAuthProviderId.google,
  initialAccount: const OAuthAccount(
    provider: OAuthProviderId.google,
    email: 'user@example.com',
    displayName: 'User',
    grantedScopes: OAuthScopes.googleCalendarEvents,
  ),
);

void main() {
  group('TodoSchedule Google fields', () {
    test('loads legacy json without Google fields', () {
      final legacy = <String, Object?>{
        'id': 't1',
        'title': '기존 할 일',
        'type': 'todo',
        'dueAtUtc': '2026-12-20T09:00:00.000Z',
        'isCompleted': false,
      };
      final parsed = TodoSchedule.fromJson(legacy);
      expect(parsed.id, 't1');
      expect(parsed.externalSource, isNull);
      expect(parsed.isAllDay, isFalse);
    });

    test('round-trips Google fields in toJson/fromJson', () {
      final now = DateTime.utc(2026, 12, 20, 10, 0);
      final item = TodoSchedule(
        id: 't2',
        title: '팀 미팅',
        type: TodoType.schedule,
        dueAtUtc: now,
        endAtUtc: now.add(const Duration(hours: 1)),
        externalSource: 'googleCalendar',
        externalId: 'evt-1',
        externalEtag: '"etag-1"',
        externalCalendarId: 'primary',
        notes: '메모',
        location: '강남',
        updatedAtUtc: now,
        isAllDay: false,
      );
      final decoded = TodoSchedule.fromJson(item.toJson());
      expect(decoded.externalSource, 'googleCalendar');
      expect(decoded.externalId, 'evt-1');
      expect(decoded.location, '강남');
      expect(decoded.notes, '메모');
      expect(decoded.endAtUtc, now.add(const Duration(hours: 1)));
    });
  });

  group('HttpGoogleCalendarService', () {
    test('lists calendars and events, inserts and deletes', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/calendarList')) {
          return http.Response(
            jsonEncode({
              'items': [
                {'id': 'primary', 'summary': '기본 캘린더', 'primary': true},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.method == 'GET' && req.url.path.endsWith('/events')) {
          return http.Response(
            jsonEncode({
              'nextSyncToken': 'sync-1',
              'items': [
                {
                  'id': 'evt-1',
                  'etag': '"e1"',
                  'summary': '주간 회의',
                  'status': 'confirmed',
                  'start': {'dateTime': '2026-12-20T09:00:00Z'},
                  'end': {'dateTime': '2026-12-20T10:00:00Z'},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.method == 'POST' && req.url.path.endsWith('/events')) {
          return http.Response(
            jsonEncode({
              'id': 'evt-new',
              'etag': '"e2"',
              'summary': '새 일정',
              'status': 'confirmed',
              'start': {'dateTime': '2026-12-21T09:00:00Z'},
              'end': {'dateTime': '2026-12-21T10:00:00Z'},
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.method == 'DELETE') {
          return http.Response('', 204);
        }
        return http.Response('Not Found', 404);
      });

      final service = HttpGoogleCalendarService(
        client: client,
        endpoints: const CloudEndpoints.production(),
      );

      final cals = await service.listCalendars();
      expect(cals.length, 1);
      expect(cals.first.id, 'primary');

      final page = await service.listEvents();
      expect(page.nextSyncToken, 'sync-1');
      expect(page.events.first.title, '주간 회의');

      final created = await service.insertEvent(
        'primary',
        TodoSchedule(
          id: 'local-1',
          title: '새 일정',
          type: TodoType.schedule,
          dueAtUtc: DateTime.utc(2026, 12, 21, 9),
        ),
      );
      expect(created.externalId, 'evt-new');

      await service.deleteEvent('primary', 'evt-new');
    });
  });

  group('HttpGoogleTasksService', () {
    test('lists and inserts tasks', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/lists')) {
          return http.Response(
            jsonEncode({
              'items': [
                {'id': '@default', 'title': '내 할 일'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.method == 'GET' && req.url.path.endsWith('/tasks')) {
          return http.Response(
            jsonEncode({
              'items': [
                {'id': 'task-1', 'title': '세금계산서', 'status': 'needsAction'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = HttpGoogleTasksService(
        client: client,
        endpoints: const CloudEndpoints.production(),
      );
      final lists = await service.listTaskLists();
      expect(lists.first.id, '@default');
      final tasks = await service.listTasks();
      expect(tasks.first.title, '세금계산서');
      expect(tasks.first.type, TodoType.todo);
    });
  });

  group('GmailSuggestionService regex extractor', () {
    test('extracts Korean meeting date and time', () {
      final candidate = HttpGmailSuggestionService.extractWithRegex(
        const GmailMessageSummary(
          id: 'm1',
          subject: '[미팅 안내] 프로젝트 미팅',
          sender: 'kim@example.com',
          snippet: '12월 24일 오후 3시에 강남역에서 미팅이 있습니다.',
        ),
        now: DateTime(2026, 12, 20),
      );
      expect(candidate, isNotNull);
      expect(candidate!.suggestedType, TodoType.schedule);
      final local = candidate.suggestedDueUtc.toLocal();
      expect(local.month, 12);
      expect(local.day, 24);
      expect(local.hour, 15);
    });

    test('ignores newsletter without schedule keywords', () {
      final candidate = HttpGmailSuggestionService.extractWithRegex(
        const GmailMessageSummary(
          id: 'm2',
          subject: '주간 AI 뉴스레터',
          sender: 'news@example.com',
          snippet: '이번 주 트렌드를 확인하세요.',
        ),
        now: DateTime(2026, 12, 20),
      );
      expect(candidate, isNull);
    });
  });

  group('GoogleSyncController', () {
    test('syncAll pulls events and respects dirty local edits', () async {
      final store = TdayStore(seed: false);
      final container = ProviderContainer(
        overrides: [
          tdayStoreProvider.overrideWith((ref) => store),
          googleOAuthSessionProvider.overrideWithValue(_signedInGoogle()),
          googleCalendarServiceProvider.overrideWithValue(
            _FakeCalendarService(
              events: [
                TodoSchedule(
                  id: 'gcal_e1',
                  title: '원격 일정',
                  type: TodoType.schedule,
                  externalSource: 'googleCalendar',
                  externalId: 'e1',
                  updatedAtUtc: DateTime.utc(2026, 12, 20, 8),
                ),
              ],
            ),
          ),
          googleTasksServiceProvider.overrideWithValue(_FakeTasksService()),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(googleSyncControllerProvider.notifier)
          .syncAll(calendarEnabled: true, tasksEnabled: true);
      expect(store.todos.any((t) => t.externalId == 'e1'), isTrue);
      expect(container.read(googleSyncControllerProvider).lastError, isNull);
    });

    test('syncAll preserves Calendar events when Tasks sync fails', () async {
      final store = TdayStore(seed: false);
      final container = ProviderContainer(
        overrides: [
          tdayStoreProvider.overrideWith((ref) => store),
          googleOAuthSessionProvider.overrideWithValue(_signedInGoogle()),
          googleCalendarServiceProvider.overrideWithValue(
            _FakeCalendarService(
              events: [
                TodoSchedule(
                  id: 'gcal_e2',
                  title: '보존되는 캘린더 일정',
                  type: TodoType.schedule,
                  externalSource: 'googleCalendar',
                  externalId: 'e2',
                  updatedAtUtc: DateTime.utc(2026, 12, 20, 8),
                ),
              ],
            ),
          ),
          googleTasksServiceProvider.overrideWithValue(_FailingTasksService()),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(googleSyncControllerProvider.notifier)
          .syncAll(calendarEnabled: true, tasksEnabled: true);

      expect(store.todos.any((t) => t.externalId == 'e2'), isTrue);
      final syncState = container.read(googleSyncControllerProvider);
      expect(syncState.calendars, isNotEmpty);
      expect(syncState.lastError, contains('권한'));
      expect(syncState.needsReauth, isTrue);
    });

    test('GoogleApiException.fromResponse distinguishes scope insufficient vs API disabled', () {
      final scopeResp = http.Response(
        jsonEncode({
          'error': {
            'code': 403,
            'message': 'Request had insufficient authentication scopes.',
            'details': [
              {'reason': 'ACCESS_TOKEN_SCOPE_INSUFFICIENT'},
            ],
          },
        }),
        403,
      );
      final scopeEx = GoogleApiException.fromResponse(
        scopeResp,
        '캘린더 일정 조회 실패',
      );
      expect(scopeEx.isScopeInsufficient, isTrue);
      expect(scopeEx.isApiDisabled, isFalse);
      expect(scopeEx.isAuthError, isTrue);
      expect(scopeEx.message, contains('권한 허용'));

      final disabledResp = http.Response(
        jsonEncode({
          'error': {
            'code': 403,
            'message': 'Google Tasks API has not been used in project 123.',
            'details': [
              {'reason': 'SERVICE_DISABLED'},
            ],
          },
        }),
        403,
      );
      final disabledEx = GoogleApiException.fromResponse(
        disabledResp,
        '할 일 목록 조회 실패',
      );
      expect(disabledEx.isApiDisabled, isTrue);
      expect(disabledEx.isScopeInsufficient, isFalse);
      expect(disabledEx.isAuthError, isFalse);
      expect(disabledEx.message, contains('Google Cloud Console'));
    });

    test('syncAll syncs multiple selected calendar profiles and prunes deselected profile events', () async {
      final store = TdayStore(seed: false);
      final container = ProviderContainer(
        overrides: [
          tdayStoreProvider.overrideWith((ref) => store),
          googleOAuthSessionProvider.overrideWithValue(_signedInGoogle()),
          googleCalendarServiceProvider.overrideWithValue(
            _MultiProfileCalendarService(),
          ),
          googleTasksServiceProvider.overrideWithValue(_FakeTasksService()),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(googleSyncControllerProvider.notifier)
          .syncAll(calendarEnabled: true, tasksEnabled: false);

      expect(store.todos.any((t) => t.externalId == 'evt_primary'), isTrue);
      expect(store.todos.any((t) => t.externalId == 'evt_family'), isTrue);
      expect(store.todos.any((t) => t.externalId == 'evt_holiday'), isTrue);
      expect(
        store.googleCalendarSyncTokenFor('byou0070@gmail.com'),
        'tok_primary',
      );
      expect(store.googleCalendarSyncTokenFor('family_cal'), 'tok_family');

      // Deselect holidays profile -> holiday event is pruned immediately.
      store.setSelectedGoogleCalendarIds({
        'byou0070@gmail.com',
        'family_cal',
      }, primaryCalendarId: 'byou0070@gmail.com');
      expect(store.todos.any((t) => t.externalId == 'evt_primary'), isTrue);
      expect(store.todos.any((t) => t.externalId == 'evt_family'), isTrue);
      expect(store.todos.any((t) => t.externalId == 'evt_holiday'), isFalse);
    });

    test('syncAll without signed-in account sets needsReauth with a single prompt message', () async {
      final store = TdayStore(seed: false);
      final container = ProviderContainer(
        overrides: [
          tdayStoreProvider.overrideWith((ref) => store),
          googleOAuthSessionProvider.overrideWithValue(
            FakeOAuthSession(provider: OAuthProviderId.google),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(googleSyncControllerProvider.notifier)
          .syncAll(calendarEnabled: true, tasksEnabled: true);

      final syncState = container.read(googleSyncControllerProvider);
      expect(syncState.needsReauth, isTrue);
      expect(syncState.lastError, '이 기기에서 Google 계정 다시 로그인이 필요합니다.');
    });
  });
}

class _MultiProfileCalendarService implements GoogleCalendarService {
  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {}

  @override
  Future<TodoSchedule> insertEvent(
    String calendarId,
    TodoSchedule schedule,
  ) async => schedule.copyWith(externalId: 'new-$calendarId');

  @override
  Future<List<GoogleCalendarInfo>> listCalendars() async => const [
    GoogleCalendarInfo(
      id: 'byou0070@gmail.com',
      summary: 'byou0070@gmail.com',
      primary: true,
      accessRole: 'owner',
    ),
    GoogleCalendarInfo(id: 'family_cal', summary: '가족', accessRole: 'writer'),
    GoogleCalendarInfo(
      id: 'holiday_cal',
      summary: '대한민국의 휴일',
      accessRole: 'reader',
    ),
  ];

  @override
  Future<GoogleEventsPage> listEvents({
    String calendarId = 'primary',
    DateTime? timeMin,
    DateTime? timeMax,
    String? syncToken,
  }) async {
    return switch (calendarId) {
      'byou0070@gmail.com' => GoogleEventsPage(
        events: [
          TodoSchedule(
            id: 'gcal_evt_primary',
            title: '내 일정',
            type: TodoType.schedule,
            externalSource: 'googleCalendar',
            externalId: 'evt_primary',
            externalCalendarId: 'byou0070@gmail.com',
          ),
        ],
        nextSyncToken: 'tok_primary',
      ),
      'family_cal' => GoogleEventsPage(
        events: [
          TodoSchedule(
            id: 'gcal_evt_family',
            title: '가족 식사',
            type: TodoType.schedule,
            externalSource: 'googleCalendar',
            externalId: 'evt_family',
            externalCalendarId: 'family_cal',
          ),
        ],
        nextSyncToken: 'tok_family',
      ),
      'holiday_cal' => GoogleEventsPage(
        events: [
          TodoSchedule(
            id: 'gcal_evt_holiday',
            title: '성탄절',
            type: TodoType.schedule,
            externalSource: 'googleCalendar',
            externalId: 'evt_holiday',
            externalCalendarId: 'holiday_cal',
          ),
        ],
        nextSyncToken: 'tok_holiday',
      ),
      _ => const GoogleEventsPage(events: []),
    };
  }

  @override
  Future<TodoSchedule> patchEvent(
    String calendarId,
    TodoSchedule schedule,
  ) async => schedule;
}

class _FakeCalendarService implements GoogleCalendarService {
  _FakeCalendarService({this.events = const []});
  final List<TodoSchedule> events;

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {}

  @override
  Future<TodoSchedule> insertEvent(
    String calendarId,
    TodoSchedule schedule,
  ) async => schedule.copyWith(externalId: 'new-e1');

  @override
  Future<List<GoogleCalendarInfo>> listCalendars() async => const [
    GoogleCalendarInfo(id: 'primary', summary: '기본', primary: true),
  ];

  @override
  Future<GoogleEventsPage> listEvents({
    String calendarId = 'primary',
    DateTime? timeMin,
    DateTime? timeMax,
    String? syncToken,
  }) async => GoogleEventsPage(events: events, nextSyncToken: 'tok-1');

  @override
  Future<TodoSchedule> patchEvent(
    String calendarId,
    TodoSchedule schedule,
  ) async => schedule;
}

class _FailingTasksService extends _FakeTasksService {
  @override
  Future<List<GoogleTaskListInfo>> listTaskLists() async {
    throw const GoogleApiException(
      403,
      '할 일 목록 조회 실패: Google 권한 승인이 필요합니다.',
      isScopeInsufficient: true,
    );
  }
}

class _FakeTasksService implements GoogleTasksService {
  @override
  Future<void> deleteTask(String taskListId, String taskId) async {}

  @override
  Future<TodoSchedule> insertTask(
    String taskListId,
    TodoSchedule schedule,
  ) async => schedule;

  @override
  Future<List<GoogleTaskListInfo>> listTaskLists() async => const [
    GoogleTaskListInfo(id: '@default', title: '할 일'),
  ];

  @override
  Future<List<TodoSchedule>> listTasks({
    String taskListId = '@default',
    bool showCompleted = true,
    DateTime? updatedMin,
  }) async => const [];

  @override
  Future<TodoSchedule> patchTask(
    String taskListId,
    TodoSchedule schedule,
  ) async => schedule;
}
