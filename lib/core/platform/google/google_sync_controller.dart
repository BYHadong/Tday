import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/data.dart';
import '../../domain/domain.dart';
import '../../logging/structured_file_logger.dart';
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
  GoogleSyncState build() {
    final known = ref.read(tdayStoreProvider).knownGoogleCalendars;
    return GoogleSyncState(calendars: known);
  }

  TdayStore get _store => ref.read(tdayStoreProvider);
  GoogleCalendarService get _calendar =>
      ref.read(googleCalendarServiceProvider);
  GoogleTasksService get _tasks => ref.read(googleTasksServiceProvider);

  void clearError() {
    state = state.copyWith(clearError: true, needsReauth: false);
  }

  Future<void> syncAll({
    bool? calendarEnabled,
    bool? tasksEnabled,
    bool force = false,
  }) async {
    if (state.isSyncing) return;
    final lastSynced = state.lastSyncedAtUtc;
    if (!force &&
        lastSynced != null &&
        DateTime.now().toUtc().difference(lastSynced) <
            const Duration(minutes: 5)) {
      return;
    }
    state = state.copyWith(
      isSyncing: true,
      clearError: true,
      needsReauth: false,
    );
    TdayLog.info('GoogleSyncController.syncAll', 'Starting Google sync');

    final settings = (calendarEnabled == null || tasksEnabled == null)
        ? await ref.read(integrationSettingsProvider.notifier).ensureLoaded()
        : null;
    final calOn = calendarEnabled ?? settings!.googleCalendarEnabled;
    final tasksOn = tasksEnabled ?? settings!.googleTasksEnabled;

    if (!calOn && !tasksOn) {
      state = state.copyWith(isSyncing: false);
      return;
    }

    final account = await ref.read(googleOAuthSessionProvider).currentAccount();
    if (account == null) {
      state = state.copyWith(
        isSyncing: false,
        calendars: state.calendars.isNotEmpty
            ? state.calendars
            : _store.knownGoogleCalendars,
        lastError: '이 기기에서 Google 계정 다시 로그인이 필요합니다.',
        needsReauth: true,
      );
      return;
    }

    await _flushPendingOps(calendarEnabled: calOn, tasksEnabled: tasksOn);

    var calendars = state.calendars;
    var taskLists = state.taskLists;
    final errors = <String>[];
    var needsReauth = false;
    var anySuccess = false;

    if (calOn) {
      try {
        try {
          calendars = await _calendar.listCalendars();
        } on GoogleApiException catch (e) {
          if (e.statusCode != 403 || e.isApiDisabled) rethrow;
          calendars = const [
            GoogleCalendarInfo(id: 'primary', summary: '기본 캘린더', primary: true),
          ];
        }
        final availableIds = calendars.map((c) => c.id).toSet();
        _store.setKnownGoogleCalendars(calendars);
        final primaryCal = calendars.cast<GoogleCalendarInfo?>().firstWhere(
          (c) => c?.primary == true,
          orElse: () => null,
        );
        _store.reconcileGoogleCalendars(
          availableIds: availableIds,
          primaryCalendarId: primaryCal?.id,
        );
        final targetCalIds = _store.selectedGoogleCalendarIds
            .where((id) => availableIds.contains(id) || id == 'primary')
            .toList();
        if (targetCalIds.isEmpty &&
            !_store.hasExplicitGoogleCalendarSelection) {
          targetCalIds.add(primaryCal?.id ?? 'primary');
        }

        final now = DateTime.now().toUtc();
        for (final calId in targetCalIds) {
          try {
            final page = await _listEventsForCalendarWithRetry(calId, now);
            for (final remote in page.events) {
              _applyRemoteSchedule(remote);
            }
            _store.setGoogleCalendarSyncTokenFor(calId, page.nextSyncToken);
            anySuccess = true;
          } on GoogleApiException catch (e) {
            if (e.isAuthError || e.isApiDisabled) rethrow;
            errors.add('${_calendarTitle(calendars, calId)}: ${e.message}');
          }
        }
        if (targetCalIds.isEmpty) {
          anySuccess = true;
        }
        _store.setGoogleSyncState(lastSyncAtUtc: now);
      } on OAuthException catch (e) {
        errors.add(e.message);
        needsReauth = needsReauth || e.needsReauth;
      } on GoogleApiException catch (e) {
        errors.add(e.message);
        needsReauth = needsReauth || e.isAuthError;
      } catch (e) {
        errors.add('Google 캘린더 동기화 실패: $e');
      }
    }

    if (tasksOn) {
      try {
        taskLists = await _tasks.listTaskLists();
        final tasks = await _tasks.listTasks(
          taskListId: _store.selectedGoogleTaskListId,
          showCompleted: true,
        );
        for (final remote in tasks) {
          _applyRemoteSchedule(remote);
        }
        _store.setGoogleSyncState(lastSyncAtUtc: DateTime.now().toUtc());
        anySuccess = true;
      } on OAuthException catch (e) {
        errors.add(e.message);
        needsReauth = needsReauth || e.needsReauth;
      } on GoogleApiException catch (e) {
        errors.add(e.message);
        needsReauth = needsReauth || e.isAuthError;
      } catch (e) {
        errors.add('Google Tasks 동기화 실패: $e');
      }
    }

    final uniqueErrors = errors.toSet().toList();
    if (uniqueErrors.isNotEmpty) {
      TdayLog.error(
        'GoogleSyncController.syncAll',
        'Google sync completed with errors: ${uniqueErrors.join("; ")}',
      );
    } else if (anySuccess) {
      TdayLog.info('GoogleSyncController.syncAll', 'Google sync succeeded');
    }
    state = state.copyWith(
      isSyncing: false,
      calendars: calendars,
      taskLists: taskLists,
      lastSyncedAtUtc: anySuccess
          ? DateTime.now().toUtc()
          : state.lastSyncedAtUtc,
      lastError: uniqueErrors.isEmpty ? null : uniqueErrors.join('\n'),
      clearError: uniqueErrors.isEmpty,
      needsReauth: needsReauth,
    );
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
    final account = await ref.read(googleOAuthSessionProvider).currentAccount();
    if (account == null) {
      _store.enqueueGoogleOp({'op': 'upsert', 'scheduleId': item.id});
      state = state.copyWith(
        lastError: '이 기기에서 Google 계정 다시 로그인이 필요합니다.',
        needsReauth: true,
      );
      return;
    }
    try {
      final TodoSchedule synced;
      if (item.type == TodoType.schedule) {
        final calId = item.externalCalendarId ?? _resolveWritableCalendarId();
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
    final account = await ref.read(googleOAuthSessionProvider).currentAccount();
    if (account == null) {
      _store.enqueueGoogleOp({
        'op': 'delete',
        'scheduleId': item.id,
        'type': item.type.name,
        'externalId': item.externalId,
        'externalCalendarId': item.externalCalendarId,
      });
      state = state.copyWith(
        lastError: '이 기기에서 Google 계정 다시 로그인이 필요합니다.',
        needsReauth: true,
      );
      return;
    }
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

  String _resolveWritableCalendarId() {
    final calendars = state.calendars;
    final selected = _store.selectedGoogleCalendarIds;
    for (final c in calendars) {
      if (c.primary && c.isWritable && selected.contains(c.id)) {
        return c.id;
      }
    }
    for (final c in calendars) {
      if (c.isWritable && selected.contains(c.id)) {
        return c.id;
      }
    }
    for (final c in calendars) {
      if (c.primary && c.isWritable) {
        return c.id;
      }
    }
    return 'primary';
  }

  String _calendarTitle(List<GoogleCalendarInfo> calendars, String calId) {
    for (final c in calendars) {
      if (c.id == calId) return c.summary;
    }
    return calId;
  }

  Future<GoogleEventsPage> _listEventsForCalendarWithRetry(
    String calendarId,
    DateTime now,
  ) async {
    final syncToken = _store.googleCalendarSyncTokenFor(calendarId);
    try {
      return await _calendar.listEvents(
        calendarId: calendarId,
        timeMin: now.subtract(const Duration(days: 30)),
        timeMax: now.add(const Duration(days: 180)),
        syncToken: syncToken,
      );
    } on GoogleApiException catch (e) {
      if (e.statusCode != 410 || syncToken == null) {
        rethrow;
      }
      _store.clearGoogleCalendarSyncToken(calendarId);
      return _calendar.listEvents(
        calendarId: calendarId,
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
            try {
              await _calendar.deleteEvent(
                calId ?? _store.selectedGoogleCalendarId,
                extId,
              );
            } catch (_) {
              continue;
            }
          } else if (type == TodoType.todo) {
            if (!tasksEnabled) continue;
            try {
              await _tasks.deleteTask(
                calId ?? _store.selectedGoogleTaskListId,
                extId,
              );
            } catch (_) {
              continue;
            }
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
      interactive: false,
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
      interactive: false,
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
      interactive: false,
    ),
  );
  return HttpGmailSuggestionService(client: client, endpoints: endpoints);
});

final googleSyncControllerProvider =
    NotifierProvider<GoogleSyncController, GoogleSyncState>(
      GoogleSyncController.new,
    );
