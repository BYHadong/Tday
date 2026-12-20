import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/data.dart';
import '../../domain/domain.dart';
import '../../../features/integrations/data/integration_settings.dart';
import '../cloud_endpoints.dart';
import '../oauth/authorized_client.dart';
import '../oauth/oauth_session.dart';
import 'gmail_suggestion_service.dart';
import 'google_calendar_service.dart';
import 'google_tasks_service.dart';

class GoogleSyncState {
  const GoogleSyncState({
    this.isSyncing = false,
    this.lastError,
    this.needsReauth = false,
    this.lastSyncedAtUtc,
    this.calendars = const [],
    this.taskLists = const [],
  });

  final bool isSyncing;
  final String? lastError;
  final bool needsReauth;
  final DateTime? lastSyncedAtUtc;
  final List<GoogleCalendarInfo> calendars;
  final List<GoogleTaskListInfo> taskLists;

  GoogleSyncState copyWith({
    bool? isSyncing,
    String? lastError,
    bool clearError = false,
    bool? needsReauth,
    DateTime? lastSyncedAtUtc,
    List<GoogleCalendarInfo>? calendars,
    List<GoogleTaskListInfo>? taskLists,
  }) {
    return GoogleSyncState(
      isSyncing: isSyncing ?? this.isSyncing,
      lastError: clearError ? null : (lastError ?? this.lastError),
      needsReauth: needsReauth ?? this.needsReauth,
      lastSyncedAtUtc: lastSyncedAtUtc ?? this.lastSyncedAtUtc,
      calendars: calendars ?? this.calendars,
      taskLists: taskLists ?? this.taskLists,
    );
  }
}

class GoogleSyncController extends Notifier<GoogleSyncState> {
  @override
  GoogleSyncState build() => const GoogleSyncState();

  TdayStore get _store => ref.read(tdayStoreProvider);
  GoogleCalendarService get _calendar =>
      ref.read(googleCalendarServiceProvider);
  GoogleTasksService get _tasks => ref.read(googleTasksServiceProvider);

  Future<void> syncAll({bool? calendarEnabled, bool? tasksEnabled}) async {
    if (state.isSyncing) return;
    state = state.copyWith(
      isSyncing: true,
      clearError: true,
      needsReauth: false,
    );

    try {
      final settings = (calendarEnabled == null || tasksEnabled == null)
          ? await ref.read(integrationSettingsProvider.notifier).ensureLoaded()
          : null;
      final calOn = calendarEnabled ?? settings!.googleCalendarEnabled;
      final tasksOn = tasksEnabled ?? settings!.googleTasksEnabled;

      await _flushPendingOps(calendarEnabled: calOn, tasksEnabled: tasksOn);

      List<GoogleCalendarInfo> calendars = state.calendars;
      List<GoogleTaskListInfo> taskLists = state.taskLists;

      if (calOn) {
        try {
          calendars = await _calendar.listCalendars();
        } on GoogleApiException catch (e) {
          if (e.statusCode != 403) rethrow;
          calendars = const [
            GoogleCalendarInfo(id: 'primary', summary: '기본 캘린더', primary: true),
          ];
        }
        final now = DateTime.now().toUtc();
        final page = await _listEventsWithSyncTokenRetry(now);
        for (final remote in page.events) {
          _applyRemoteSchedule(remote);
        }
        _store.setGoogleSyncState(
          syncToken: page.nextSyncToken,
          lastSyncAtUtc: now,
        );
      }

      if (tasksOn) {
        taskLists = await _tasks.listTaskLists();
        final tasks = await _tasks.listTasks(
          taskListId: _store.selectedGoogleTaskListId,
          showCompleted: true,
        );
        for (final remote in tasks) {
          _applyRemoteSchedule(remote);
        }
        _store.setGoogleSyncState(lastSyncAtUtc: DateTime.now().toUtc());
      }

      state = state.copyWith(
        isSyncing: false,
        calendars: calendars,
        taskLists: taskLists,
        lastSyncedAtUtc: DateTime.now().toUtc(),
      );
    } on OAuthException catch (e) {
      state = state.copyWith(
        isSyncing: false,
        lastError: e.message,
        needsReauth: e.needsReauth,
      );
    } on GoogleApiException catch (e) {
      state = state.copyWith(
        isSyncing: false,
        lastError: e.message,
        needsReauth: e.isAuthError,
      );
    } catch (e) {
      state = state.copyWith(isSyncing: false, lastError: 'Google 동기화 실패: $e');
    }
  }

  void _applyRemoteSchedule(TodoSchedule remote) {
    final extId = remote.externalId;
    if (extId == null) return;

    if (remote.isDeleted) {
      _store.removeSyncedTodoScheduleByExternalId(extId);
      return;
    }

    final existing = _store.todos.cast<TodoSchedule?>().firstWhere(
      (t) => t?.externalId == extId,
      orElse: () => null,
    );

    if (existing != null && _store.dirtyScheduleIds.contains(existing.id)) {
      final localUpdated = existing.updatedAtUtc;
      final remoteUpdated = remote.updatedAtUtc;
      if (localUpdated != null &&
          (remoteUpdated == null || localUpdated.isAfter(remoteUpdated))) {
        return;
      }
      _store.clearScheduleDirty(existing.id);
    }

    _store.upsertSyncedTodoSchedule(remote);
  }

  Future<void> pushCreateOrUpdate(
    TodoSchedule item, {
    bool enabled = true,
  }) async {
    if (!enabled || item.type == TodoType.habit) return;
    _store.markScheduleDirty(item.id);
    try {
      final TodoSchedule synced;
      if (item.type == TodoType.schedule) {
        final calId =
            item.externalCalendarId ?? _store.selectedGoogleCalendarId;
        synced = item.externalId == null
            ? await _calendar.insertEvent(calId, item)
            : await _calendar.patchEvent(calId, item);
      } else {
        final listId =
            item.externalCalendarId ?? _store.selectedGoogleTaskListId;
        synced = item.externalId == null
            ? await _tasks.insertTask(listId, item)
            : await _tasks.patchTask(listId, item);
      }
      _store.clearScheduleDirty(item.id);
      _store.upsertSyncedTodoSchedule(synced);
    } catch (_) {
      _store.enqueueGoogleOp({'op': 'upsert', 'scheduleId': item.id});
    }
  }

  Future<void> pushDelete(TodoSchedule item, {bool enabled = true}) async {
    if (!enabled || item.externalId == null) return;
    try {
      if (item.type == TodoType.schedule) {
        final calId =
            item.externalCalendarId ?? _store.selectedGoogleCalendarId;
        await _calendar.deleteEvent(calId, item.externalId!);
      } else if (item.type == TodoType.todo) {
        final listId =
            item.externalCalendarId ?? _store.selectedGoogleTaskListId;
        await _tasks.deleteTask(listId, item.externalId!);
      }
    } catch (_) {
      _store.enqueueGoogleOp({
        'op': 'delete',
        'scheduleId': item.id,
        'type': item.type.name,
        'externalId': item.externalId,
        'externalCalendarId': item.externalCalendarId,
      });
    }
  }

  Future<GoogleEventsPage> _listEventsWithSyncTokenRetry(DateTime now) async {
    try {
      return await _calendar.listEvents(
        calendarId: _store.selectedGoogleCalendarId,
        timeMin: now.subtract(const Duration(days: 30)),
        timeMax: now.add(const Duration(days: 180)),
        syncToken: _store.googleCalendarSyncToken,
      );
    } on GoogleApiException catch (e) {
      if (e.statusCode != 410 || _store.googleCalendarSyncToken == null) {
        rethrow;
      }
      _store.clearGoogleCalendarSyncToken();
      return _calendar.listEvents(
        calendarId: _store.selectedGoogleCalendarId,
        timeMin: now.subtract(const Duration(days: 30)),
        timeMax: now.add(const Duration(days: 180)),
        syncToken: null,
      );
    }
  }

  Future<void> _flushPendingOps({
    required bool calendarEnabled,
    required bool tasksEnabled,
  }) async {
    final ops = List<Map<String, Object?>>.from(_store.pendingGoogleOps);
    for (var i = ops.length - 1; i >= 0; i--) {
      final op = ops[i];
      final kind = op['op'] as String?;
      final scheduleId = op['scheduleId'] as String?;
      if (kind == 'upsert' && scheduleId != null) {
        final item = _store.todos.cast<TodoSchedule?>().firstWhere(
          (t) => t?.id == scheduleId,
          orElse: () => null,
        );
        if (item == null) {
          _store.removeGoogleOpAt(i);
          continue;
        }
        final isEnabled = item.type == TodoType.schedule
            ? calendarEnabled
            : tasksEnabled;
        if (!isEnabled) continue;
        await pushCreateOrUpdate(item, enabled: true);
        _store.removeGoogleOpAt(i);
      } else if (kind == 'delete') {
        final extId = op['externalId'] as String?;
        final typeName = op['type'] as String?;
        final calId = op['externalCalendarId'] as String?;
        if (extId != null && typeName != null) {
          final type = TodoType.values.byName(typeName);
          if (type == TodoType.schedule) {
            if (!calendarEnabled) continue;
            await _calendar.deleteEvent(
              calId ?? _store.selectedGoogleCalendarId,
              extId,
            );
          } else if (type == TodoType.todo) {
            if (!tasksEnabled) continue;
            await _tasks.deleteTask(
              calId ?? _store.selectedGoogleTaskListId,
              extId,
            );
          }
        }
        _store.removeGoogleOpAt(i);
      }
    }
  }
}

final googleCalendarServiceProvider = Provider<GoogleCalendarService>((ref) {
  final session = ref.watch(googleOAuthSessionProvider);
  final endpoints = ref.watch(cloudEndpointsProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) => session.accessToken(
      scopes: OAuthScopes.googleCalendarEvents,
      forceRefresh: forceRefresh,
    ),
  );
  return HttpGoogleCalendarService(client: client, endpoints: endpoints);
});

final googleTasksServiceProvider = Provider<GoogleTasksService>((ref) {
  final session = ref.watch(googleOAuthSessionProvider);
  final endpoints = ref.watch(cloudEndpointsProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) => session.accessToken(
      scopes: OAuthScopes.googleTasks,
      forceRefresh: forceRefresh,
    ),
  );
  return HttpGoogleTasksService(client: client, endpoints: endpoints);
});

final gmailSuggestionServiceProvider = Provider<GmailSuggestionService>((ref) {
  final session = ref.watch(googleOAuthSessionProvider);
  final endpoints = ref.watch(cloudEndpointsProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) => session.accessToken(
      scopes: OAuthScopes.gmailReadonly,
      forceRefresh: forceRefresh,
    ),
  );
  return HttpGmailSuggestionService(client: client, endpoints: endpoints);
});

final googleSyncControllerProvider =
    NotifierProvider<GoogleSyncController, GoogleSyncState>(
      GoogleSyncController.new,
    );
