import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../domain/domain.dart';
import '../logging/structured_file_logger.dart';
import '../platform/payment_notification_parser.dart';
import '../utils/utils.dart';
import 'seed_data.dart';
import 'tday_store_sync.dart';

/// Budget utilization summary for a category or monthly total.
class BudgetProgress {
  const BudgetProgress({required this.spent, required this.limit});

  final int spent;
  final int limit;

  double get ratio => limit <= 0 ? 0.0 : (spent / limit).clamp(0.0, 1.0);
  bool get isOverBudget => limit > 0 && spent > limit;
}

/// 3-axis (Time × Expense × Habit) cross-analysis insight.
class LeakInsight {
  const LeakInsight({
    required this.id,
    required this.title,
    required this.description,
    required this.impactAmount,
  });

  final String id;
  final String title;
  final String description;
  final int impactAmount;
}

/// Reactive central store for Tday lifelog data and its persistence.
///
/// Widgets reach it through `tdayStoreProvider` (Riverpod), never through
/// constructor parameters.
class TdayStore extends ChangeNotifier {
  TdayStore({Clock? clock, bool seed = true, this.onPersist})
    : _clock = clock ?? defaultClock {
    if (seed) {
      loadSampleSeedData(notify: false);
    } else {
      _categories
        ..clear()
        ..addAll(TdaySeedData.categories());
    }
  }

  final Clock _clock;
  final Future<void> Function(Map<String, Object?>)? onPersist;

  ThemeMode _themeMode = ThemeMode.system;
  LlmConfig _llmConfig = const LlmConfig();
  AppSettings _appSettings = const AppSettings();

  final List<Category> _categories = [];
  final List<ActivityBlock> _activities = [];
  final List<PaymentLog> _payments = [];
  final List<Subscription> _subscriptions = [];
  final List<Budget> _budgets = [];
  final List<DebtLoanRecord> _debtLoans = [];
  final List<TodoSchedule> _todos = [];
  final List<HabitLog> _habitLogs = [];
  final List<QuickNote> _quickNotes = [];
  final List<RoutineTemplate> _routineTemplates = [];
  final List<RawNotificationItem> _rawNotifications = [];
  final List<ChangeLog> _changeLogs = [];
  final List<PairedDevice> _pairedDevices = [];
  final List<RagChunk> _ragChunks = [];
  final List<Reservation> _reservations = [];
  final List<LocationVisit> _locationVisits = [];
  final List<DeviceActivitySession> _deviceActivitySessions = [];
  final List<SleepCandidate> _pendingSleepCandidates = [];
  final Set<String> _dismissedSleepCandidateIds = {};
  final Map<String, bool> _reminderEnabled = {};
  final Map<String, DateTime> _tombstones = {};
  bool _persistScheduled = false;

  List<SleepCandidate> get pendingSleepCandidates =>
      List.unmodifiable(_pendingSleepCandidates);
  Set<String> get dismissedSleepCandidateIds =>
      Set.unmodifiable(_dismissedSleepCandidateIds);

  /// Returns unconfirmed sleep candidates intersecting the overnight window
  /// associated with [localDayStart] (ignoring dismissed or already-logged sleep).
  List<SleepCandidate> sleepCandidatesForDate(DateTime localDayStart) {
    final dayStart = DateTime(
      localDayStart.year,
      localDayStart.month,
      localDayStart.day,
    );
    final dayEnd = dayStart.add(const Duration(days: 1));
    final sleepBlocks = _activities
        .where((a) => !a.isDeleted && a.categoryId == 'cat_sleep')
        .toList();
    return _pendingSleepCandidates.where((c) {
      if (_dismissedSleepCandidateIds.contains(c.id)) return false;
      final localEnd = c.endUtc.toLocal();
      final localStart = c.startUtc.toLocal();
      final belongsToDay =
          (!localEnd.isBefore(dayStart) && localEnd.isBefore(dayEnd)) ||
          (!localStart.isBefore(dayStart) && localStart.isBefore(dayEnd));
      if (!belongsToDay) return false;
      return !sleepBlocks.any((b) => c.overlaps(b.startUtc, b.endUtc));
    }).toList();
  }

  /// Stores deduplicated sleep candidates, skipping dismissed IDs and intervals
  /// already covered by an existing `cat_sleep` [ActivityBlock].
  void ingestSleepCandidates(List<SleepCandidate> candidates) {
    if (candidates.isEmpty) return;
    final sleepBlocks = _activities
        .where((a) => !a.isDeleted && a.categoryId == 'cat_sleep')
        .toList();
    var changed = false;
    for (final c in candidates) {
      if (c.id.isEmpty || !c.endUtc.isAfter(c.startUtc)) continue;
      if (_dismissedSleepCandidateIds.contains(c.id)) continue;
      if (sleepBlocks.any((b) => c.overlaps(b.startUtc, b.endUtc))) continue;
      final sameIdIdx = _pendingSleepCandidates.indexWhere((e) => e.id == c.id);
      if (sameIdIdx >= 0) {
        if (_pendingSleepCandidates[sameIdIdx] != c) {
          _pendingSleepCandidates[sameIdIdx] = c;
          changed = true;
        }
        continue;
      }
      final overlapIdx = _pendingSleepCandidates.indexWhere(
        (e) => e.overlaps(c.startUtc, c.endUtc),
      );
      if (overlapIdx >= 0) {
        final existing = _pendingSleepCandidates[overlapIdx];
        if (c.source.tierPriority < existing.source.tierPriority) {
          _pendingSleepCandidates[overlapIdx] = c;
          changed = true;
        }
        continue;
      }
      _pendingSleepCandidates.add(c);
      changed = true;
    }
    if (changed) _commit();
  }

  /// Commits a detected [SleepCandidate] as a user-confirmed `cat_sleep` block
  /// and removes it from the pending suggestions list.
  ActivityBlock confirmSleepCandidate(SleepCandidate candidate) {
    final now = _clock();
    final block = ActivityBlock(
      id: 'act_sleep_${candidate.startUtc.millisecondsSinceEpoch}',
      title: '수면',
      startUtc: candidate.startUtc.toUtc(),
      endUtc: candidate.endUtc.toUtc(),
      categoryId: 'cat_sleep',
      note: candidate.stagesSummary ?? '',
      sourceVersion: SourceVersion.userEdited,
      updatedAtUtc: now,
    );
    _pendingSleepCandidates.removeWhere((c) => c.id == candidate.id);
    _dismissedSleepCandidateIds.remove(candidate.id);
    _activities.removeWhere((a) => a.id == block.id);
    _activities.add(block);
    _commit();
    return block;
  }

  /// Removes a pending sleep candidate so it can be re-evaluated after custom save.
  void removePendingSleepCandidate(String id) {
    final before = _pendingSleepCandidates.length;
    _pendingSleepCandidates.removeWhere((c) => c.id == id);
    if (_pendingSleepCandidates.length != before) {
      _commit();
    }
  }

  /// Dismisses a sleep candidate so it will not be prompted again.
  void dismissSleepCandidate(String id) {
    final added = _dismissedSleepCandidateIds.add(id);
    final before = _pendingSleepCandidates.length;
    _pendingSleepCandidates.removeWhere((c) => c.id == id);
    if (added || _pendingSleepCandidates.length != before) {
      _commit();
    }
  }

  /// Restores a previously dismissed sleep candidate (for Undo).
  void restoreDismissedSleepCandidate(SleepCandidate candidate) {
    _dismissedSleepCandidateIds.remove(candidate.id);
    if (!_pendingSleepCandidates.any((c) => c.id == candidate.id)) {
      _pendingSleepCandidates.add(candidate);
    }
    _commit();
  }

  // --- Google sync ---
  final Set<String> _processedGmailIds = {};
  final Set<String> _dirtyScheduleIds = {};
  final List<Map<String, Object?>> _pendingGoogleOps = [];
  final Set<String> _selectedGoogleCalendarIds = {'primary'};
  bool _hasExplicitGoogleCalendarSelection = false;
  DateTime? _calendarSelectionUpdatedAtUtc;
  final List<GoogleCalendarInfo> _knownGoogleCalendars = [];
  final Map<String, String> _googleCalendarSyncTokens = {};
  String _selectedGoogleTaskListId = '@default';
  DateTime? _lastGoogleSyncAtUtc;

  Set<String> get processedGmailIds => Set.unmodifiable(_processedGmailIds);
  Set<String> get dirtyScheduleIds => Set.unmodifiable(_dirtyScheduleIds);
  List<Map<String, Object?>> get pendingGoogleOps =>
      List.unmodifiable(_pendingGoogleOps);
  Set<String> get selectedGoogleCalendarIds =>
      Set.unmodifiable(_selectedGoogleCalendarIds);
  bool get hasExplicitGoogleCalendarSelection =>
      _hasExplicitGoogleCalendarSelection;
  List<GoogleCalendarInfo> get knownGoogleCalendars =>
      List.unmodifiable(_knownGoogleCalendars);
  String get selectedGoogleCalendarId => _selectedGoogleCalendarIds.isEmpty
      ? 'primary'
      : _selectedGoogleCalendarIds.first;
  String? get googleCalendarSyncToken =>
      googleCalendarSyncTokenFor(selectedGoogleCalendarId);
  String? googleCalendarSyncTokenFor(String calendarId) =>
      _googleCalendarSyncTokens[calendarId];
  String get selectedGoogleTaskListId => _selectedGoogleTaskListId;
  DateTime? get lastGoogleSyncAtUtc => _lastGoogleSyncAtUtc;

  bool isGmailProcessed(String messageId) =>
      _processedGmailIds.contains(messageId);

  void markGmailProcessed(String messageId) {
    if (_processedGmailIds.add(messageId)) {
      _commit();
    }
  }

  void markScheduleDirty(String id) {
    if (_dirtyScheduleIds.add(id)) {
      _commit();
    }
  }

  void clearScheduleDirty(String id) {
    if (_dirtyScheduleIds.remove(id)) {
      _commit();
    }
  }

  void enqueueGoogleOp(Map<String, Object?> op) {
    _pendingGoogleOps.add(op);
    _commit();
  }

  void removeGoogleOpAt(int index) {
    if (index >= 0 && index < _pendingGoogleOps.length) {
      _pendingGoogleOps.removeAt(index);
      _commit();
    }
  }

  void setSelectedGoogleCalendarId(String id) {
    setSelectedGoogleCalendarIds({id});
  }

  void setSelectedGoogleCalendarIds(
    Set<String> ids, {
    String? primaryCalendarId,
    bool purgeUnselected = true,
  }) {
    _hasExplicitGoogleCalendarSelection = true;
    _calendarSelectionUpdatedAtUtc = _clock();
    _selectedGoogleCalendarIds
      ..clear()
      ..addAll(ids);
    if (purgeUnselected) {
      final effectiveIds = <String>{
        ...ids,
        if (primaryCalendarId != null && ids.contains(primaryCalendarId))
          'primary',
      };
      _todos.removeWhere(
        (t) =>
            t.externalSource == 'googleCalendar' &&
            !_dirtyScheduleIds.contains(t.id) &&
            t.externalCalendarId != null &&
            !effectiveIds.contains(t.externalCalendarId),
      );
      _googleCalendarSyncTokens.removeWhere((calId, _) => !ids.contains(calId));
    }
    _commit();
  }

  /// Inserts or updates a single known Google Calendar profile (e.g. custom alias).
  void upsertKnownGoogleCalendar(GoogleCalendarInfo info) {
    final idx = _knownGoogleCalendars.indexWhere((c) => c.id == info.id);
    if (idx < 0) {
      _knownGoogleCalendars.add(info);
    } else {
      _knownGoogleCalendars[idx] = info;
    }
    _commit();
  }

  /// Returns `true` when an event from [externalCalendarId] should be visible
  /// under the active calendar profile selection.
  bool isCalendarProfileVisible(String? externalCalendarId) {
    if (externalCalendarId == null || !_hasExplicitGoogleCalendarSelection) {
      return true;
    }
    if (_selectedGoogleCalendarIds.isEmpty) return false;
    if (_selectedGoogleCalendarIds.contains(externalCalendarId)) return true;
    if (_selectedGoogleCalendarIds.contains('primary')) {
      final isPrimary = _knownGoogleCalendars.any(
        (c) => c.id == externalCalendarId && c.primary,
      );
      if (isPrimary) return true;
    }
    return false;
  }

  void setKnownGoogleCalendars(List<GoogleCalendarInfo> calendars) {
    _knownGoogleCalendars
      ..clear()
      ..addAll(calendars);
    _commit();
  }

  void reconcileGoogleCalendars({
    required Set<String> availableIds,
    String? primaryCalendarId,
  }) {
    if (availableIds.isEmpty) return;
    var changed = false;
    if (primaryCalendarId != null &&
        availableIds.contains(primaryCalendarId) &&
        _selectedGoogleCalendarIds.contains('primary')) {
      _selectedGoogleCalendarIds
        ..remove('primary')
        ..add(primaryCalendarId);
      final legacyToken = _googleCalendarSyncTokens.remove('primary');
      if (legacyToken != null &&
          !_googleCalendarSyncTokens.containsKey(primaryCalendarId)) {
        _googleCalendarSyncTokens[primaryCalendarId] = legacyToken;
      }
      for (var i = 0; i < _todos.length; i++) {
        final t = _todos[i];
        if (t.externalSource == 'googleCalendar' &&
            t.externalCalendarId == 'primary') {
          _todos[i] = t.copyWith(externalCalendarId: primaryCalendarId);
        }
      }
      changed = true;
    }
    if (!_hasExplicitGoogleCalendarSelection &&
        (_selectedGoogleCalendarIds.length != availableIds.length ||
            !_selectedGoogleCalendarIds.containsAll(availableIds))) {
      _selectedGoogleCalendarIds
        ..clear()
        ..addAll(availableIds);
      changed = true;
    }
    if (changed) _commit();
  }

  void setSelectedGoogleTaskListId(String id) {
    if (_selectedGoogleTaskListId == id) return;
    _selectedGoogleTaskListId = id;
    _commit();
  }

  void setGoogleCalendarSyncTokenFor(String calendarId, String? syncToken) {
    if (syncToken == null || syncToken.isEmpty) {
      if (_googleCalendarSyncTokens.remove(calendarId) != null) {
        _commit();
      }
      return;
    }
    if (_googleCalendarSyncTokens[calendarId] == syncToken) return;
    _googleCalendarSyncTokens[calendarId] = syncToken;
    _commit();
  }

  void setGoogleSyncState({String? syncToken, DateTime? lastSyncAtUtc}) {
    if (syncToken != null) {
      _googleCalendarSyncTokens[selectedGoogleCalendarId] = syncToken;
    }
    if (lastSyncAtUtc != null) _lastGoogleSyncAtUtc = lastSyncAtUtc;
    _commit();
  }

  /// Clears the stored Google Calendar incremental syncToken so the next sync
  /// performs a full list (e.g. after a 410 GONE response).
  void clearGoogleCalendarSyncToken([String? calendarId]) {
    if (calendarId != null) {
      if (_googleCalendarSyncTokens.remove(calendarId) != null) {
        _commit();
      }
      return;
    }
    if (_googleCalendarSyncTokens.isEmpty) return;
    _googleCalendarSyncTokens.clear();
    _commit();
  }

  /// Removes any demo/sample seed records from the store and ensures all
  /// default categories exist. Returns `true` if the store was modified.
  bool purgeDemoSeedData({bool notify = true}) {
    const demoIds = TdaySeedData.demoEntityIds;
    var changed = false;

    void removeWhereChanged<T>(List<T> list, bool Function(T) test) {
      final before = list.length;
      list.removeWhere(test);
      if (list.length != before) changed = true;
    }

    removeWhereChanged(_activities, (a) => demoIds.contains(a.id));
    removeWhereChanged(_payments, (p) => demoIds.contains(p.id));
    removeWhereChanged(_subscriptions, (s) => demoIds.contains(s.id));
    removeWhereChanged(_budgets, (b) => demoIds.contains(b.id));
    removeWhereChanged(_todos, (t) => demoIds.contains(t.id));
    removeWhereChanged(
      _habitLogs,
      (h) => demoIds.contains(h.id) || demoIds.contains(h.todoScheduleId),
    );
    removeWhereChanged(_routineTemplates, (r) => demoIds.contains(r.id));
    removeWhereChanged(_rawNotifications, (n) => demoIds.contains(n.id));
    removeWhereChanged(_reservations, (r) => demoIds.contains(r.id));
    removeWhereChanged(_ragChunks, (r) => demoIds.contains(r.id));
    removeWhereChanged(
      _changeLogs,
      (c) => demoIds.contains(c.id) || demoIds.contains(c.entityId),
    );

    final existingCategoryIds = _categories.map((c) => c.id).toSet();
    for (final cat in TdaySeedData.categories()) {
      if (!existingCategoryIds.contains(cat.id)) {
        _categories.add(cat);
        changed = true;
      }
    }

    if (changed) {
      if (notify) {
        _commit();
      } else {
        onPersist?.call(toJson());
      }
    }
    return changed;
  }

  /// Inserts or updates a [TodoSchedule] from Google without duplicating
  /// items that share the same [TodoSchedule.externalId].
  void upsertSyncedTodoSchedule(TodoSchedule item) {
    final extId = item.externalId;
    final idx = extId == null
        ? _todos.indexWhere((t) => t.id == item.id)
        : _todos.indexWhere((t) => t.externalId == extId || t.id == item.id);
    if (idx == -1) {
      _todos.add(item);
    } else {
      final existing = _todos[idx];
      _todos[idx] = item.copyWith(id: existing.id);
    }
    _commit();
  }

  /// Removes a synced item by [externalId] unless it has unsynced local edits.
  void removeSyncedTodoScheduleByExternalId(String externalId) {
    final idx = _todos.indexWhere((t) => t.externalId == externalId);
    if (idx == -1) return;
    final existing = _todos[idx];
    if (_dirtyScheduleIds.contains(existing.id)) return;
    _todos[idx] = existing.copyWith(isDeleted: true);
    _commit();
  }
  // --- End Google sync ---

  ThemeMode get themeMode => _themeMode;
  LlmConfig get llmConfig => _llmConfig;
  AppSettings get appSettings => _appSettings;

  List<Category> get categories => List.unmodifiable(_categories);
  List<ActivityBlock> get activities =>
      List.unmodifiable(_activities.where((a) => !a.isDeleted));
  List<PaymentLog> get payments =>
      List.unmodifiable(_payments.where((p) => !p.isDeleted));
  List<Subscription> get subscriptions => List.unmodifiable(_subscriptions);
  List<Budget> get budgets => List.unmodifiable(_budgets);
  List<TodoSchedule> get todos =>
      List.unmodifiable(_todos.where((t) => !t.isDeleted));
  List<HabitLog> get habitLogs => List.unmodifiable(_habitLogs);
  List<QuickNote> get quickNotes =>
      List.unmodifiable(_quickNotes.where((n) => !n.isDeleted));
  List<RoutineTemplate> get routineTemplates =>
      List.unmodifiable(_routineTemplates);
  List<RawNotificationItem> get rawNotifications =>
      List.unmodifiable(_rawNotifications);
  int get pendingQueueCount =>
      _rawNotifications.where((n) => !n.isParsed).length;
  List<ChangeLog> get changeLogs => List.unmodifiable(_changeLogs);
  List<PairedDevice> get pairedDevices => List.unmodifiable(_pairedDevices);
  List<RagChunk> get ragChunks => List.unmodifiable(_ragChunks);
  List<Reservation> get reservations =>
      List.unmodifiable(_reservations.where((r) => !r.isDeleted));
  List<LocationVisit> get locationVisits => List.unmodifiable(_locationVisits);
  List<DeviceActivitySession> get deviceActivitySessions =>
      List.unmodifiable(_deviceActivitySessions.where((s) => !s.isDeleted));
  Map<String, bool> get reminderOverrides => Map.unmodifiable(_reminderEnabled);

  /// Returns non-deleted [DeviceActivitySession] records intersecting [localDayStart].
  List<DeviceActivitySession> deviceActivitySessionsForDate(
    DateTime localDayStart,
  ) {
    final dayStart = DateTime(
      localDayStart.year,
      localDayStart.month,
      localDayStart.day,
    );
    final dayEnd = dayStart.add(const Duration(days: 1));
    final list = _deviceActivitySessions.where((s) {
      if (s.isDeleted) return false;
      final localStart = s.startedAtUtc.toLocal();
      final localEnd = s.endedAtUtc.toLocal();
      if (s.kind == ActivitySessionKind.powerState) {
        return !localStart.isBefore(dayStart) && localStart.isBefore(dayEnd);
      }
      return localEnd.isAfter(dayStart) && localStart.isBefore(dayEnd);
    }).toList();
    list.sort((a, b) => a.startedAtUtc.compareTo(b.startedAtUtc));
    return List.unmodifiable(list);
  }

  /// Idempotently upserts coalesced [DeviceActivitySession] records and returns
  /// the number of inserted or updated entries.
  int upsertDeviceActivitySessions(Iterable<DeviceActivitySession> sessions) {
    var changedCount = 0;
    for (final incoming in sessions) {
      if (incoming.id.isEmpty || incoming.appId.isEmpty) continue;
      final idx = _deviceActivitySessions.indexWhere(
        (s) =>
            s.id == incoming.id ||
            (s.devicePlatform == incoming.devicePlatform &&
                s.kind == incoming.kind &&
                s.appId.toLowerCase() == incoming.appId.toLowerCase() &&
                s.startedAtUtc == incoming.startedAtUtc),
      );
      if (idx < 0) {
        _deviceActivitySessions.add(incoming);
        changedCount++;
        continue;
      }
      final existing = _deviceActivitySessions[idx];
      final shouldReplace =
          incoming.updatedAtUtc.isAfter(existing.updatedAtUtc) ||
          incoming.endedAtUtc.isAfter(existing.endedAtUtc) ||
          (incoming.isDeleted && !existing.isDeleted) ||
          (existing.detailTitle == null && incoming.detailTitle != null);
      if (shouldReplace && existing != incoming) {
        _deviceActivitySessions[idx] = incoming.copyWith(id: existing.id);
        changedCount++;
      }
    }
    if (changedCount > 0) _commit();
    return changedCount;
  }

  /// Removes [DeviceActivitySession] entries older than [retainDays].
  int pruneOldDeviceActivitySessions({int retainDays = 30}) {
    final cutoff = _clock().toUtc().subtract(Duration(days: retainDays));
    final before = _deviceActivitySessions.length;
    _deviceActivitySessions.removeWhere((s) => s.endedAtUtc.isBefore(cutoff));
    final removed = before - _deviceActivitySessions.length;
    if (removed > 0) _commit();
    return removed;
  }

  Map<String, Category> get categoriesById => {
    for (final c in _categories) c.id: c,
  };

  void _commit() {
    notifyListeners();
    if (onPersist == null || _persistScheduled) return;
    _persistScheduled = true;
    scheduleMicrotask(() {
      _persistScheduled = false;
      final hook = onPersist;
      if (hook != null) {
        unawaited(
          hook(toJson()).catchError((Object e, StackTrace st) {
            TdayLog.error(
              'TdayStore._commit',
              'Failed to persist store',
              error: e,
              stack: st,
            );
          }),
        );
      }
    });
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _commit();
  }

  void updateAppSettings(AppSettings settings) {
    _appSettings = settings;
    _commit();
  }

  /// Populates realistic Korean seed data.
  void loadSampleSeedData({bool notify = true}) {
    final now = _clock();
    _categories
      ..clear()
      ..addAll(TdaySeedData.categories());
    _activities
      ..clear()
      ..addAll(TdaySeedData.activities(now));
    _payments
      ..clear()
      ..addAll(TdaySeedData.payments(now));
    _subscriptions
      ..clear()
      ..addAll(TdaySeedData.subscriptions(now));
    _budgets
      ..clear()
      ..addAll(TdaySeedData.budgets(now));
    _todos
      ..clear()
      ..addAll(TdaySeedData.todos(now));
    _habitLogs
      ..clear()
      ..addAll(TdaySeedData.habitLogs(now));
    _routineTemplates
      ..clear()
      ..addAll(TdaySeedData.routineTemplates());
    _rawNotifications
      ..clear()
      ..addAll(TdaySeedData.rawNotifications(now));
    _pairedDevices
      ..clear()
      ..addAll(TdaySeedData.pairedDevices(now));
    _ragChunks
      ..clear()
      ..addAll(TdaySeedData.ragChunks(now));
    _reservations
      ..clear()
      ..addAll(TdaySeedData.reservations(now));
    _locationVisits.clear();
    _deviceActivitySessions.clear();
    _reminderEnabled.clear();
    if (notify) _commit();
  }

  /// Wipes all user data while preserving vault & onboarding flags.
  void wipeAllData() {
    _activities.clear();
    _payments.clear();
    _subscriptions.clear();
    _budgets.clear();
    _debtLoans.clear();
    _todos.clear();
    _habitLogs.clear();
    _quickNotes.clear();
    _routineTemplates.clear();
    _rawNotifications.clear();
    _changeLogs.clear();
    _pairedDevices.clear();
    _ragChunks.clear();
    _reservations.clear();
    _locationVisits.clear();
    _deviceActivitySessions.clear();
    _reminderEnabled.clear();
    _tombstones.clear();
    _dailyDiaries.clear();
    _voiceChunks.clear();
    _voiceTranscripts.clear();
    _calendarSelectionUpdatedAtUtc = null;
    _categories
      ..clear()
      ..addAll(TdaySeedData.categories());
    _appSettings = _appSettings.copyWith(
      clearPinCodeHash: true,
      isAppLockEnabled: false,
      isLanConnected: false,
      isVaultInitialized: true,
      hasCompletedOnboarding: true,
    );
    _commit();
  }

  bool upsertActivity(ActivityBlock block) {
    final idx = _activities.indexWhere((a) => a.id == block.id);
    if (idx == -1) {
      _activities.add(block);
      _commit();
      return true;
    }
    final existing = _activities[idx];
    if (existing.sourceVersion == SourceVersion.userEdited &&
        block.sourceVersion == SourceVersion.aiDraft) {
      return false;
    }
    _recordChange(
      entityType: 'ActivityBlock',
      entityId: block.id,
      fieldName: 'title',
      oldValue: existing.title,
      newValue: block.title,
      changedBy: block.sourceVersion,
    );
    _activities[idx] = block;
    _commit();
    return true;
  }

  void deleteActivity(String id) {
    final idx = _activities.indexWhere((a) => a.id == id);
    if (idx == -1 || _activities[idx].isDeleted) return;
    _activities[idx] = _activities[idx].copyWith(
      isDeleted: true,
      updatedAtUtc: _clock(),
    );
    _recordChange(
      entityType: 'ActivityBlock',
      entityId: id,
      fieldName: 'isDeleted',
      oldValue: 'false',
      newValue: 'true',
      changedBy: SourceVersion.userEdited,
    );
    _commit();
  }

  bool upsertPayment(PaymentLog payment) {
    final stamped = payment.copyWith(updatedAtUtc: _clock());
    final idx = _payments.indexWhere((p) => p.id == stamped.id);
    if (idx == -1) {
      _payments.add(stamped);
      _commit();
      return true;
    }
    final existing = _payments[idx];
    if (existing.sourceVersion == SourceVersion.userEdited &&
        stamped.sourceVersion == SourceVersion.aiDraft) {
      return false;
    }
    _recordChange(
      entityType: 'PaymentLog',
      entityId: stamped.id,
      fieldName: 'amount',
      oldValue: existing.amount.toString(),
      newValue: stamped.amount.toString(),
      changedBy: stamped.sourceVersion,
    );
    _payments[idx] = stamped;
    _commit();
    return true;
  }

  void deletePayment(String id) {
    final idx = _payments.indexWhere((p) => p.id == id);
    if (idx == -1 || _payments[idx].isDeleted) return;
    _payments[idx] = _payments[idx].copyWith(
      isDeleted: true,
      updatedAtUtc: _clock(),
    );
    _recordChange(
      entityType: 'PaymentLog',
      entityId: id,
      fieldName: 'isDeleted',
      oldValue: 'false',
      newValue: 'true',
      changedBy: SourceVersion.userEdited,
    );
    _commit();
  }

  /// Restores a soft-deleted payment notification or manual expense.
  bool restorePayment(String id) {
    final idx = _payments.indexWhere((p) => p.id == id);
    if (idx == -1 || !_payments[idx].isDeleted) return false;
    _payments[idx] = _payments[idx].copyWith(
      isDeleted: false,
      updatedAtUtc: _clock(),
    );
    _recordChange(
      entityType: 'PaymentLog',
      entityId: id,
      fieldName: 'isDeleted',
      oldValue: 'true',
      newValue: 'false',
      changedBy: SourceVersion.userEdited,
    );
    _commit();
    return true;
  }

  /// Hides an unlinked payment notification from the linking tray without
  /// deleting it from the ledger.
  bool dismissPaymentLink(String id) {
    final idx = _payments.indexWhere((p) => p.id == id);
    if (idx == -1 || _payments[idx].isDeleted) return false;
    if (_payments[idx].skipActivityLink) return false;
    _payments[idx] = _payments[idx].copyWith(
      skipActivityLink: true,
      updatedAtUtc: _clock(),
    );
    _commit();
    return true;
  }

  /// Restores a previously dismissed payment notification to the linking tray.
  bool restorePaymentLinkDismiss(String id) {
    final idx = _payments.indexWhere((p) => p.id == id);
    if (idx == -1 || !_payments[idx].skipActivityLink) return false;
    _payments[idx] = _payments[idx].copyWith(
      skipActivityLink: false,
      updatedAtUtc: _clock(),
    );
    _commit();
    return true;
  }

  void upsertSubscription(Subscription sub) {
    final stamped = sub.copyWith(updatedAtUtc: _clock());
    _tombstones.remove('subscription:${stamped.id}');
    final idx = _subscriptions.indexWhere((s) => s.id == stamped.id);
    if (idx == -1) {
      _subscriptions.add(stamped);
    } else {
      _subscriptions[idx] = stamped;
    }
    _commit();
  }

  void deleteSubscription(String id) {
    _subscriptions.removeWhere((s) => s.id == id);
    _tombstones['subscription:$id'] = _clock();
    _commit();
  }

  void upsertBudget(Budget budget) {
    final stamped = budget.copyWith(updatedAtUtc: _clock());
    _tombstones.remove('budget:${stamped.id}');
    final idx = _budgets.indexWhere(
      (b) =>
          b.id == stamped.id ||
          (b.categoryId == stamped.categoryId &&
              b.monthKey == stamped.monthKey),
    );
    if (idx == -1) {
      _budgets.add(stamped);
    } else {
      final existing = _budgets[idx];
      final updated = stamped.id == existing.id
          ? stamped
          : stamped.copyWith(id: existing.id);
      _budgets[idx] = updated;
      for (var i = _budgets.length - 1; i >= 0; i--) {
        if (i != idx &&
            _budgets[i].categoryId == updated.categoryId &&
            _budgets[i].monthKey == updated.monthKey) {
          _budgets.removeAt(i);
        }
      }
    }
    _commit();
  }

  void deleteBudget(String id) {
    _budgets.removeWhere((b) => b.id == id);
    _tombstones['budget:$id'] = _clock();
    _commit();
  }

  List<DebtLoanRecord> get debtLoans => List.unmodifiable(_debtLoans);

  void upsertDebtLoan(DebtLoanRecord record, {bool syncTodo = false}) {
    final now = _clock();
    var stamped = record.copyWith(updatedAtUtc: now);

    if (syncTodo && stamped.dueDateUtc != null) {
      final todoId = stamped.linkedTodoId ?? 'todo_debt_${stamped.id}';
      final todoTitle =
          '${stamped.counterparty} · ${stamped.title} (${stamped.isReceivable ? "받을 돈" : "갚을 돈"})';
      final todoIdx = _todos.indexWhere((t) => t.id == todoId);
      if (todoIdx == -1) {
        _todos.add(
          TodoSchedule(
            id: todoId,
            title: todoTitle,
            type: TodoType.todo,
            dueAtUtc: stamped.dueDateUtc,
            isCompleted: stamped.isSettled,
            updatedAtUtc: now,
          ),
        );
      } else {
        _todos[todoIdx] = _todos[todoIdx].copyWith(
          title: todoTitle,
          dueAtUtc: stamped.dueDateUtc,
          isCompleted: stamped.isSettled,
          isDeleted: false,
          updatedAtUtc: now,
        );
      }
      stamped = stamped.copyWith(linkedTodoId: todoId);
    } else if (stamped.linkedTodoId != null) {
      final todoIdx = _todos.indexWhere((t) => t.id == stamped.linkedTodoId);
      if (todoIdx != -1 && !_todos[todoIdx].isDeleted) {
        _todos[todoIdx] = _todos[todoIdx].copyWith(
          isDeleted: true,
          updatedAtUtc: now,
        );
      }
      stamped = stamped.copyWith(clearLinkedTodoId: true);
    }

    stamped = _reconcileDebtLoanExpense(stamped, now);

    final idx = _debtLoans.indexWhere((d) => d.id == stamped.id);
    if (idx == -1) {
      _debtLoans.add(stamped);
    } else {
      _debtLoans[idx] = stamped;
    }
    _commit();
  }

  void toggleDebtLoanSettled(String id) {
    final idx = _debtLoans.indexWhere((d) => d.id == id);
    if (idx == -1) return;
    final now = _clock();
    final current = _debtLoans[idx];
    final nextSettled = !current.isSettled;
    var updated = current.copyWith(
      isSettled: nextSettled,
      settledAtUtc: nextSettled ? now : null,
      clearSettledAt: !nextSettled,
      updatedAtUtc: now,
    );

    if (updated.linkedTodoId != null) {
      final todoIdx = _todos.indexWhere((t) => t.id == updated.linkedTodoId);
      if (todoIdx != -1 && !_todos[todoIdx].isDeleted) {
        _todos[todoIdx] = _todos[todoIdx].copyWith(
          isCompleted: nextSettled,
          updatedAtUtc: now,
        );
      }
    }

    updated = _reconcileDebtLoanExpense(updated, now);
    _debtLoans[idx] = updated;
    _commit();
  }

  void deleteDebtLoan(String id) {
    final idx = _debtLoans.indexWhere((d) => d.id == id);
    if (idx == -1) return;
    final now = _clock();
    final existing = _debtLoans.removeAt(idx);
    _tombstones['debtLoan:$id'] = now;

    if (existing.linkedTodoId != null) {
      final todoIdx = _todos.indexWhere((t) => t.id == existing.linkedTodoId);
      if (todoIdx != -1 && !_todos[todoIdx].isDeleted) {
        _todos[todoIdx] = _todos[todoIdx].copyWith(
          isDeleted: true,
          updatedAtUtc: now,
        );
      }
    }
    if (existing.linkedPaymentId != null) {
      final payIdx = _payments.indexWhere(
        (p) => p.id == existing.linkedPaymentId,
      );
      if (payIdx != -1 && !_payments[payIdx].isDeleted) {
        _payments[payIdx] = _payments[payIdx].copyWith(
          isDeleted: true,
          updatedAtUtc: now,
        );
      }
    }
    _commit();
  }

  DebtLoanRecord _reconcileDebtLoanExpense(
    DebtLoanRecord record,
    DateTime now,
  ) {
    final shouldRecordExpense =
        record.isPayable &&
        record.isSettled &&
        record.recordAsExpenseWhenSettled;

    if (shouldRecordExpense) {
      final payId = record.linkedPaymentId ?? 'pay_debt_${record.id}';
      final merchant = '${record.counterparty} · ${record.title}';
      final payIdx = _payments.indexWhere((p) => p.id == payId);
      if (payIdx == -1) {
        _payments.add(
          PaymentLog(
            id: payId,
            amount: record.amount,
            categoryId: record.categoryId,
            merchant: merchant,
            timestampUtc: record.settledAtUtc ?? now,
            memo: record.memo ?? '정산 완료 자동 지출',
            sourceVersion: SourceVersion.userEdited,
            updatedAtUtc: now,
          ),
        );
      } else {
        _payments[payIdx] = _payments[payIdx].copyWith(
          amount: record.amount,
          categoryId: record.categoryId,
          merchant: merchant,
          memo: record.memo ?? _payments[payIdx].memo,
          isDeleted: false,
          updatedAtUtc: now,
        );
      }
      return record.copyWith(linkedPaymentId: payId);
    }

    if (record.linkedPaymentId != null) {
      final payIdx = _payments.indexWhere(
        (p) => p.id == record.linkedPaymentId,
      );
      if (payIdx != -1 && !_payments[payIdx].isDeleted) {
        _payments[payIdx] = _payments[payIdx].copyWith(
          isDeleted: true,
          updatedAtUtc: now,
        );
      }
      return record.copyWith(clearLinkedPaymentId: true);
    }
    return record;
  }

  void upsertTodo(TodoSchedule todo) {
    final stamped = todo.copyWith(updatedAtUtc: _clock());
    final idx = _todos.indexWhere((t) => t.id == stamped.id);
    if (idx == -1) {
      _todos.add(stamped);
    } else {
      _todos[idx] = stamped;
    }
    _commit();
  }

  void deleteTodo(String id) {
    final idx = _todos.indexWhere((t) => t.id == id);
    if (idx == -1 || _todos[idx].isDeleted) return;
    _todos[idx] = _todos[idx].copyWith(isDeleted: true, updatedAtUtc: _clock());
    _recordChange(
      entityType: 'TodoSchedule',
      entityId: id,
      fieldName: 'isDeleted',
      oldValue: 'false',
      newValue: 'true',
      changedBy: SourceVersion.userEdited,
    );
    _commit();
  }

  void toggleTodo(String id) {
    final idx = _todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final now = _clock();
    final nextCompleted = !_todos[idx].isCompleted;
    _todos[idx] = _todos[idx].copyWith(
      isCompleted: nextCompleted,
      updatedAtUtc: now,
    );
    final debtIdx = _debtLoans.indexWhere((d) => d.linkedTodoId == id);
    if (debtIdx != -1) {
      var linked = _debtLoans[debtIdx].copyWith(
        isSettled: nextCompleted,
        settledAtUtc: nextCompleted ? now : null,
        clearSettledAt: !nextCompleted,
        updatedAtUtc: now,
      );
      linked = _reconcileDebtLoanExpense(linked, now);
      _debtLoans[debtIdx] = linked;
    }
    _commit();
  }

  bool isHabitCompletedOn(String todoId, DateTime dateLocal) {
    final key = formatDateKey(dateLocal);
    return _habitLogs.any(
      (h) => h.todoScheduleId == todoId && h.dateKey == key && h.isCompleted,
    );
  }

  void toggleHabitForDate(String todoId, DateTime dateLocal) {
    final key = formatDateKey(dateLocal);
    final idx = _habitLogs.indexWhere(
      (h) => h.todoScheduleId == todoId && h.dateKey == key,
    );
    if (idx == -1) {
      _tombstones.remove('habitLog:$todoId:$key');
      _habitLogs.add(
        HabitLog(
          id: 'hlog_${_clock().microsecondsSinceEpoch}',
          todoScheduleId: todoId,
          dateKey: key,
          completedAtUtc: _clock(),
        ),
      );
    } else {
      _habitLogs.removeAt(idx);
      _tombstones['habitLog:$todoId:$key'] = _clock();
    }
    _commit();
  }

  int habitStreakDays(String todoId, {DateTime? asOfLocal}) {
    final base = asOfLocal ?? _clock().toLocal();
    var streak = 0;
    for (var i = 0; i < 365; i++) {
      final d = base.subtract(Duration(days: i));
      if (!isHabitCompletedOn(todoId, d)) break;
      streak++;
    }
    return streak;
  }

  double habitMonthlyRate(String todoId, int year, int month) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    var done = 0;
    for (var day = 1; day <= daysInMonth; day++) {
      if (isHabitCompletedOn(todoId, DateTime(year, month, day))) {
        done++;
      }
    }
    return daysInMonth == 0 ? 0.0 : done / daysInMonth;
  }

  ActivityBlock? convertTodoToActivity(String todoId) {
    final idx = _todos.indexWhere((t) => t.id == todoId && !t.isDeleted);
    if (idx == -1) return null;
    final todo = _todos[idx];
    final now = _clock();
    final block = ActivityBlock(
      id: 'act_todo_${now.microsecondsSinceEpoch}',
      title: todo.title,
      startUtc: now,
      endUtc: now.add(const Duration(minutes: 30)),
      categoryId: todo.categoryId ?? 'cat_work',
      updatedAtUtc: now,
    );
    upsertActivity(block);
    return block;
  }

  void upsertRoutineTemplate(RoutineTemplate template) {
    final stamped = template.copyWith(updatedAtUtc: _clock());
    _tombstones.remove('routineTemplate:${stamped.id}');
    final idx = _routineTemplates.indexWhere((r) => r.id == stamped.id);
    if (idx == -1) {
      _routineTemplates.add(stamped);
    } else {
      _routineTemplates[idx] = stamped;
    }
    _commit();
  }

  void deleteRoutineTemplate(String id) {
    _routineTemplates.removeWhere((r) => r.id == id);
    _tombstones['routineTemplate:$id'] = _clock();
    _commit();
  }

  List<ActivityBlock> findOverlappingActivities(
    DateTime startUtc,
    DateTime endUtc,
  ) {
    return activities
        .where((a) => a.startUtc.isBefore(endUtc) && a.endUtc.isAfter(startUtc))
        .toList();
  }

  List<ActivityBlock> applyRoutineTemplate(
    String templateId,
    DateTime localDate,
  ) {
    final idx = _routineTemplates.indexWhere((r) => r.id == templateId);
    if (idx == -1) return const [];
    final template = _routineTemplates[idx];
    final blocks = template.blocks.isNotEmpty
        ? template.blocks
        : [
            RoutineTemplateBlock(
              title: template.title,
              categoryId: template.categoryId,
              startMinuteOfDay: template.preferredStartMinuteOfDay,
              durationMinutes: template.defaultDurationMinutes,
            ),
          ];

    final created = <ActivityBlock>[];
    final now = _clock();
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      final startLocal = DateTime(
        localDate.year,
        localDate.month,
        localDate.day,
      ).add(Duration(minutes: b.startMinuteOfDay));
      final startUtc = startLocal.toUtc();
      final endUtc = startUtc.add(Duration(minutes: b.durationMinutes));
      final act = ActivityBlock(
        id: 'act_rt_${now.microsecondsSinceEpoch}_$i',
        title: b.title,
        startUtc: startUtc,
        endUtc: endUtc,
        categoryId: b.categoryId,
        updatedAtUtc: now,
      );
      _activities.add(act);
      created.add(act);
    }
    _commit();
    return created;
  }

  void addQuickNote(
    String content, {
    int? amount,
    String? mood,
    String? receiptPath,
  }) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final now = _clock();
    _quickNotes.add(
      QuickNote(
        id: 'note_${now.microsecondsSinceEpoch}',
        content: trimmed,
        createdAtUtc: now,
        amount: amount,
        mood: mood,
        receiptPath: receiptPath,
        updatedAtUtc: now,
      ),
    );
    _commit();
  }

  void deleteQuickNote(String id) {
    final idx = _quickNotes.indexWhere((n) => n.id == id);
    if (idx == -1) return;
    _quickNotes[idx] = _quickNotes[idx].copyWith(
      isDeleted: true,
      updatedAtUtc: _clock(),
    );
    _commit();
  }

  ActivityBlock? convertQuickNoteToActivity(String noteId) {
    final idx = _quickNotes.indexWhere((n) => n.id == noteId && !n.isDeleted);
    if (idx == -1) return null;
    final note = _quickNotes[idx];
    final now = _clock();
    final block = ActivityBlock(
      id: 'act_note_${now.microsecondsSinceEpoch}',
      title: note.content,
      startUtc: note.createdAtUtc,
      endUtc: note.createdAtUtc.add(const Duration(minutes: 30)),
      categoryId: 'cat_work',
      updatedAtUtc: now,
    );
    _quickNotes[idx] = note.copyWith(
      isProcessed: true,
      activityBlockId: block.id,
      updatedAtUtc: now,
    );
    upsertActivity(block);
    return block;
  }

  PaymentLog? convertQuickNoteToPayment(String noteId) {
    final idx = _quickNotes.indexWhere((n) => n.id == noteId && !n.isDeleted);
    if (idx == -1) return null;
    final note = _quickNotes[idx];
    final pay = PaymentLog(
      id: 'pay_note_${_clock().microsecondsSinceEpoch}',
      timestampUtc: note.createdAtUtc,
      amount: note.amount ?? 0,
      merchant: note.content,
      categoryId: 'cat_food',
    );
    _quickNotes[idx] = note.copyWith(isProcessed: true);
    upsertPayment(pay);
    return pay;
  }

  bool revertChangeLog(String changeLogId) {
    final logIdx = _changeLogs.indexWhere((c) => c.id == changeLogId);
    if (logIdx == -1) return false;
    final log = _changeLogs[logIdx];

    if (log.entityType == 'ActivityBlock') {
      final idx = _activities.indexWhere((a) => a.id == log.entityId);
      if (idx == -1) return false;
      if (log.fieldName == 'isDeleted') {
        _activities[idx] = _activities[idx].copyWith(
          isDeleted: false,
          updatedAtUtc: _clock(),
        );
      } else if (log.fieldName == 'title') {
        _activities[idx] = _activities[idx].copyWith(
          title: log.oldValue,
          updatedAtUtc: _clock(),
        );
      }
      _commit();
      return true;
    }

    if (log.entityType == 'PaymentLog') {
      final idx = _payments.indexWhere((p) => p.id == log.entityId);
      if (idx == -1) return false;
      if (log.fieldName == 'isDeleted') {
        _payments[idx] = _payments[idx].copyWith(
          isDeleted: false,
          updatedAtUtc: _clock(),
        );
      } else if (log.fieldName == 'amount') {
        final oldAmount = int.tryParse(log.oldValue);
        if (oldAmount == null) return false;
        _payments[idx] = _payments[idx].copyWith(
          amount: oldAmount,
          updatedAtUtc: _clock(),
        );
      }
      _commit();
      return true;
    }

    if (log.entityType == 'TodoSchedule') {
      final idx = _todos.indexWhere((t) => t.id == log.entityId);
      if (idx == -1) return false;
      if (log.fieldName == 'isDeleted') {
        _todos[idx] = _todos[idx].copyWith(
          isDeleted: false,
          updatedAtUtc: _clock(),
        );
      }
      _commit();
      return true;
    }
    return false;
  }

  List<List<PaymentLog>> findDuplicatePayments() {
    final approvalRegex = RegExp(r'승인\s*(\d{5,12})');
    final groups = <String, List<PaymentLog>>{};
    for (final p in payments.where((p) => !p.isCancelled)) {
      final key =
          '${formatDateKey(p.timestampUtc.toLocal())}|${p.amount}|${p.merchant.trim()}';
      groups.putIfAbsent(key, () => []).add(p);
    }
    final result = <List<PaymentLog>>[];
    for (final group in groups.values) {
      if (group.length <= 1) continue;
      final approvals = <String>{};
      var hasDistinctApprovals = false;
      for (final p in group) {
        final approval = approvalRegex.firstMatch(p.memo)?.group(1);
        if (approval != null && approval.isNotEmpty) {
          if (approvals.isNotEmpty && !approvals.contains(approval)) {
            hasDistinctApprovals = true;
          }
          approvals.add(approval);
        }
      }
      if (hasDistinctApprovals && approvals.length == group.length) {
        continue;
      }
      result.add(group);
    }
    return result;
  }

  /// Atomically imports a batch of [PaymentLog] items in a single commit,
  /// optionally auto-linking matching [Subscription]s and [ActivityBlock]s.
  ///
  /// Returns IDs of newly inserted payments so callers can offer undo.
  List<String> importPaymentsBatch(
    List<PaymentLog> items, {
    bool autoLinkActivities = true,
    bool autoLinkSubscriptions = true,
  }) {
    if (items.isEmpty) return const [];
    final approvalRegex = RegExp(r'승인\s*(\d{5,12})');
    final now = _clock();
    final createdIds = <String>[];
    var changed = false;

    for (final rawItem in items) {
      var item = rawItem.copyWith(updatedAtUtc: now);
      final approval = approvalRegex.firstMatch(item.memo)?.group(1);

      if (item.isCancelled && approval != null && approval.isNotEmpty) {
        final matchIdx = _payments.indexWhere(
          (p) =>
              !p.isDeleted &&
              !p.isCancelled &&
              approvalRegex.firstMatch(p.memo)?.group(1) == approval,
        );
        if (matchIdx != -1) {
          _payments[matchIdx] = _payments[matchIdx].copyWith(
            isCancelled: true,
            updatedAtUtc: now,
          );
          changed = true;
          continue;
        }
      }

      if (autoLinkSubscriptions &&
          !item.isCancelled &&
          !item.isIncome &&
          item.subscriptionId == null) {
        final matchedSub = PaymentNotificationParser.matchSubscription(
          merchant: item.merchant,
          amount: item.amount,
          timestampUtc: item.timestampUtc,
          subscriptions: _subscriptions,
        );
        if (matchedSub != null) {
          item = item.copyWith(subscriptionId: matchedSub.id);
        }
      }

      if (autoLinkActivities && item.activityBlockId == null) {
        final matchedAct = _activities.where((a) {
          if (a.isDeleted) return false;
          return !item.timestampUtc.isBefore(a.startUtc) &&
              !item.timestampUtc.isAfter(a.endUtc);
        }).firstOrNull;
        if (matchedAct != null) {
          item = item.copyWith(activityBlockId: matchedAct.id);
        }
      }

      final existingIdx = _payments.indexWhere((p) => p.id == item.id);
      if (existingIdx == -1) {
        _payments.add(item);
        createdIds.add(item.id);
      } else {
        _payments[existingIdx] = item;
      }
      changed = true;
    }

    if (changed) {
      _commit();
    }
    return createdIds;
  }

  void mergeDuplicatePayments(String keepId, List<String> removeIds) {
    for (final id in removeIds) {
      if (id != keepId) deletePayment(id);
    }
  }

  BudgetProgress budgetProgress(String categoryId, String monthKey) {
    final budget = _budgets.cast<Budget?>().firstWhere(
      (b) => b!.categoryId == categoryId && b.monthKey == monthKey,
      orElse: () => null,
    );
    final paymentSpend = payments
        .where(
          (p) =>
              p.categoryId == categoryId &&
              formatDateKey(p.timestampUtc.toLocal()).startsWith(monthKey),
        )
        .fold<int>(0, (sum, p) => sum + p.effectiveAmount);
    final subSpend = _subscriptions
        .where((s) => s.isActive && s.categoryId == categoryId)
        .fold<int>(0, (sum, s) => sum + s.monthlyEquivalentAmount);
    return BudgetProgress(
      spent: paymentSpend + subSpend,
      limit: budget?.limitAmount ?? 0,
    );
  }

  BudgetProgress monthlyTotalBudgetProgress(String monthKey) {
    final limit = _budgets
        .where((b) => b.monthKey == monthKey)
        .fold<int>(0, (s, b) => s + b.limitAmount);
    final paymentSpend = payments
        .where(
          (p) => formatDateKey(p.timestampUtc.toLocal()).startsWith(monthKey),
        )
        .fold<int>(0, (s, p) => s + p.effectiveAmount);
    final subSpend = _subscriptions
        .where((s) => s.isActive)
        .fold<int>(0, (s, sub) => s + sub.monthlyEquivalentAmount);
    return BudgetProgress(spent: paymentSpend + subSpend, limit: limit);
  }

  List<LeakInsight> leakInsights() {
    final insights = <LeakInsight>[];
    final cafePayments = payments
        .where((p) => p.categoryId == 'cat_cafe' && p.effectiveAmount > 0)
        .toList();
    final cafeSpend = cafePayments.fold<int>(
      0,
      (s, p) => s + p.effectiveAmount,
    );
    if (cafeSpend > 0) {
      final topMerchant = cafePayments.first.merchant;
      insights.add(
        LeakInsight(
          id: 'leak_cafe',
          title: '오후 카페 지출 집중',
          description:
              '$topMerchant 등 카페 지출 ${cafePayments.length}건, 총 ${formatKrw(cafeSpend)}입니다.',
          impactAmount: cafeSpend,
        ),
      );
    }
    final activeSubs = _subscriptions.where((s) => s.isActive).toList();
    final subTotal = activeSubs.fold<int>(
      0,
      (s, sub) => s + sub.monthlyEquivalentAmount,
    );
    if (subTotal > 0) {
      final subNames = activeSubs.take(2).map((s) => s.name).join(', ');
      insights.add(
        LeakInsight(
          id: 'leak_sub',
          title: '고정 구독 점검',
          description:
              '$subNames 등 활성 구독 ${activeSubs.length}건, 월 ${formatKrw(subTotal)}입니다.',
          impactAmount: subTotal,
        ),
      );
    }
    return insights;
  }

  RagChunk _paymentToChunk(PaymentLog p) {
    final catName = categoryById(p.categoryId)?.name ?? p.categoryId;
    final status = p.isCancelled
        ? '취소됨'
        : (p.isRefund || p.refundedAmount > 0 ? '부분환불' : '정상');
    return RagChunk(
      id: 'live_pay_${p.id}',
      sourceType: 'payment',
      sourceId: p.id,
      dateKey: formatDateKey(p.timestampUtc.toLocal()),
      text:
          '${p.merchant} ${formatKrw(p.effectiveAmount)} [$catName/$status] ${p.memo}'
              .trim(),
    );
  }

  RagChunk _activityToChunk(ActivityBlock a) {
    final catName = categoryById(a.categoryId)?.name ?? a.categoryId;
    return RagChunk(
      id: 'live_act_${a.id}',
      sourceType: 'activity',
      sourceId: a.id,
      dateKey: formatDateKey(a.startUtc.toLocal()),
      text: '${a.title} [$catName] ${a.note}'.trim(),
    );
  }

  List<RagChunk> buildLiveSearchCorpus() {
    final chunks = <RagChunk>[];
    final seen = <String>{};

    for (final a in activities) {
      seen.add('activity:${a.id}');
      chunks.add(_activityToChunk(a));
    }
    for (final p in payments) {
      seen.add('payment:${p.id}');
      chunks.add(_paymentToChunk(p));
    }
    for (final n in quickNotes) {
      seen.add('note:${n.id}');
      chunks.add(
        RagChunk(
          id: 'live_note_${n.id}',
          sourceType: 'note',
          sourceId: n.id,
          dateKey: formatDateKey(n.createdAtUtc.toLocal()),
          text: n.content,
        ),
      );
    }
    for (final s in _subscriptions.where((s) => s.isActive)) {
      seen.add('subscription:${s.id}');
      chunks.add(
        RagChunk(
          id: 'live_sub_${s.id}',
          sourceType: 'subscription',
          sourceId: s.id,
          dateKey: formatDateKey(s.nextBillingDateUtc.toLocal()),
          text:
              '${s.name} ${formatKrw(s.amount)} [${s.isYearly ? '연간' : '월간'}] ${s.billingScheduleLabel}',
        ),
      );
    }
    for (final t in todos) {
      seen.add('todo:${t.id}');
      chunks.add(
        RagChunk(
          id: 'live_todo_${t.id}',
          sourceType: 'todo',
          sourceId: t.id,
          dateKey: formatDateKey((t.dueAtUtc ?? _clock()).toLocal()),
          text: t.title,
        ),
      );
    }
    for (final v in _voiceTranscripts.where((s) => !s.isDeleted)) {
      seen.add('voice_transcript:${v.id}');
      chunks.add(
        RagChunk(
          id: 'live_voice_${v.id}',
          sourceType: 'voice_transcript',
          sourceId: v.id,
          dateKey: v.dateKey,
          text: v.text,
        ),
      );
    }
    for (final d in _dailyDiaries) {
      seen.add('daily_diary:${d.dateKey}');
      chunks.add(
        RagChunk(
          id: 'live_diary_${d.dateKey}',
          sourceType: 'daily_diary',
          sourceId: d.dateKey,
          dateKey: d.dateKey,
          text: d.text,
        ),
      );
    }
    for (final c in _ragChunks) {
      if (!seen.contains('${c.sourceType}:${c.sourceId}')) {
        chunks.add(c);
      }
    }
    return chunks;
  }

  ({String answer, List<RagChunk> citations}) queryLocalAi(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return (answer: '검색어를 입력해 주세요.', citations: const []);
    }
    final lower = trimmed.toLowerCase();

    // 1. Cancelled / refunded payments
    if (lower.contains('취소') || lower.contains('환불')) {
      final matched = _payments
          .where(
            (p) =>
                !p.isDeleted &&
                (p.isCancelled || p.isRefund || p.refundedAmount > 0),
          )
          .toList();
      if (matched.isEmpty) {
        return (answer: '현재 취소되거나 환불된 결제 내역이 없습니다.', citations: const []);
      }
      final lines = [
        for (var i = 0; i < matched.length; i++)
          '${i + 1}. ${matched[i].merchant} (${formatKrw(matched[i].amount)}) - ${matched[i].isCancelled ? '취소됨' : '환불 ${formatKrw(matched[i].refundedAmount)}'}',
      ].join('\n');
      return (
        answer: '취소/환불 결제 내역 ${matched.length}건입니다:\n$lines',
        citations: matched.map(_paymentToChunk).toList(),
      );
    }

    // 2. Top expenses
    if (lower.contains('top') ||
        lower.contains('상위') ||
        lower.contains('가장 많이') ||
        lower.contains('이번 주 지출')) {
      final nowLocal = _clock().toLocal();
      var candidates = payments.where(
        (p) => !p.isCancelled && p.effectiveAmount > 0,
      );
      if (lower.contains('이번 주')) {
        final weekStart = DateTime(
          nowLocal.year,
          nowLocal.month,
          nowLocal.day,
        ).subtract(const Duration(days: 6));
        candidates = candidates.where(
          (p) => !p.timestampUtc.toLocal().isBefore(weekStart),
        );
      } else if (lower.contains('이번 달')) {
        final monthKey =
            '${nowLocal.year.toString().padLeft(4, '0')}-${nowLocal.month.toString().padLeft(2, '0')}';
        candidates = candidates.where(
          (p) => formatDateKey(p.timestampUtc.toLocal()).startsWith(monthKey),
        );
      }
      final sorted = candidates.toList()
        ..sort((a, b) => b.effectiveAmount.compareTo(a.effectiveAmount));
      final top = sorted.take(3).toList();
      if (top.isEmpty) {
        return (answer: '해당 기간의 지출 내역이 없습니다.', citations: const []);
      }
      final total = top.fold<int>(0, (s, p) => s + p.effectiveAmount);
      final lines = [
        for (var i = 0; i < top.length; i++)
          '${i + 1}. ${top[i].merchant}: ${formatKrw(top[i].effectiveAmount)}',
      ].join('\n');
      return (
        answer: '상위 지출 ${top.length}건 (합계 ${formatKrw(total)}):\n$lines',
        citations: top.map(_paymentToChunk).toList(),
      );
    }

    // 3. Time / study trends
    if (lower.contains('시간') ||
        lower.contains('추이') ||
        lower.contains('공부') ||
        lower.contains('학습') ||
        lower.contains('운동') ||
        lower.contains('수면') ||
        lower.contains('업무')) {
      final keywordMap = {
        '공부': 'cat_study',
        '학습': 'cat_study',
        '운동': 'cat_health',
        '수면': 'cat_sleep',
        '업무': 'cat_work',
      };
      String? targetCatId;
      for (final entry in keywordMap.entries) {
        if (lower.contains(entry.key)) {
          targetCatId = entry.value;
          break;
        }
      }
      final matched = activities.where((a) {
        if (targetCatId != null) return a.categoryId == targetCatId;
        return true;
      }).toList();
      if (matched.isEmpty) {
        return (answer: '일치하는 시간 기록이 없습니다.', citations: const []);
      }
      final totalMins = matched.fold<int>(0, (s, a) => s + a.durationMinutes);
      final lines = matched
          .take(5)
          .map(
            (a) => '• ${a.title} (${formatDurationMinutes(a.durationMinutes)})',
          )
          .join('\n');
      return (
        answer:
            '총 ${formatDurationMinutes(totalMins)} (${matched.length}건):\n$lines',
        citations: matched.take(5).map(_activityToChunk).toList(),
      );
    }

    // 4. Total / sum
    if (lower.contains('총금액') ||
        lower.contains('합계') ||
        lower.contains('얼마') ||
        lower.contains('총 지출')) {
      const stopWords = {
        '총금액',
        '합계',
        '얼마',
        '얼마야',
        '총',
        '지출',
        '쓴',
        '사용한',
        '결제한',
        '알려줘',
        '보여줘',
        '지난달',
        '이번달',
        '이번주',
        '지난주',
        '올해',
        '오늘',
        '어제',
      };
      final queryGroups = lower
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty && !stopWords.contains(t))
          .map(
            (t) =>
                HybridSearchEngine.stemKoreanTokens(t)
                    .where((s) => !stopWords.contains(s))
                    .toSet(),
          )
          .where((g) => g.isNotEmpty)
          .toList();
      final matched = payments.where((p) {
        if (p.isCancelled || p.effectiveAmount <= 0) return false;
        if (queryGroups.isEmpty) return true;
        final catName = categoryById(p.categoryId)?.name ?? '';
        final paymentStems = HybridSearchEngine.stemKoreanTokens(
          '${p.merchant} $catName ${p.memo}',
        ).toSet();
        return queryGroups.every((g) => g.any(paymentStems.contains));
      }).toList();
      final total = matched.fold<int>(0, (s, p) => s + p.effectiveAmount);
      return (
        answer: '총 ${matched.length}건 합계 ${formatKrw(total)}입니다.',
        citations: matched.take(5).map(_paymentToChunk).toList(),
      );
    }

    // 5. Default hybrid search
    var hits = const HybridSearchEngine().search(
      query: query,
      chunks: buildLiveSearchCorpus(),
      limit: 5,
    );
    // BM25 ranks a record that matches any word. For a multi-word query such
    // as "성수동 카페", keep only records that match every word when any do.
    final wordGroups = lower
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => HybridSearchEngine.stemKoreanTokens(w).toSet())
        .where((g) => g.isNotEmpty)
        .toList();
    if (wordGroups.length > 1) {
      final strict = hits.where((h) {
        final text = h.chunk.text.toLowerCase();
        return wordGroups.every((g) => g.any(text.contains));
      }).toList();
      if (strict.isNotEmpty) hits = strict;
    }
    if (hits.isEmpty) {
      return (answer: '"$query"와 일치하는 로컬 기록을 찾지 못했습니다.', citations: const []);
    }
    final summary = hits
        .map((h) => '• [${h.chunk.dateKey}] ${h.chunk.text}')
        .join('\n');
    return (
      answer: '로컬 기록 ${hits.length}건을 찾았습니다:\n$summary',
      citations: hits.map((h) => h.chunk).toList(),
    );
  }

  String answerNaturalQuery(String query) => queryLocalAi(query).answer;

  Category? categoryById(String id) {
    for (final c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  void upsertCategory(Category category) {
    _tombstones.remove('category:${category.id}');
    final idx = _categories.indexWhere((c) => c.id == category.id);
    if (idx == -1) {
      _categories.add(category);
    } else {
      _categories[idx] = category;
    }
    _commit();
  }

  /// Reorders the categories matching [orderedIds] while keeping other categories in place.
  void reorderCategories(List<String> orderedIds) {
    if (orderedIds.length < 2) return;
    final idSet = orderedIds.toSet();
    final byId = {for (final c in _categories) c.id: c};
    final orderedItems = [
      for (final id in orderedIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
    if (orderedItems.length < 2) return;
    var cursor = 0;
    for (var i = 0; i < _categories.length; i++) {
      if (idSet.contains(_categories[i].id) && cursor < orderedItems.length) {
        _categories[i] = orderedItems[cursor++];
      }
    }
    _commit();
  }

  void deleteCategory(String id) {
    for (var i = 0; i < _categories.length; i++) {
      if (_categories[i].parentCategoryId == id) {
        _categories[i] = Category(
          id: _categories[i].id,
          name: _categories[i].name,
          type: _categories[i].type,
          parentCategoryId: null,
          tone: _categories[i].tone,
          iconName: _categories[i].iconName,
          isDefault: _categories[i].isDefault,
        );
      }
    }
    for (var i = 0; i < _activities.length; i++) {
      if (_activities[i].categoryId == id) {
        _activities[i] = _activities[i].copyWith(categoryId: 'cat_work');
      }
    }
    for (var i = 0; i < _payments.length; i++) {
      if (_payments[i].categoryId == id) {
        _payments[i] = _payments[i].copyWith(categoryId: 'cat_food');
      }
    }
    _categories.removeWhere((c) => c.id == id);
    _tombstones['category:$id'] = _clock();
    _commit();
  }

  void upsertPairedDevice(PairedDevice device) {
    final idx = _pairedDevices.indexWhere((d) => d.id == device.id);
    if (idx == -1) {
      _pairedDevices.add(device);
    } else {
      _pairedDevices[idx] = device;
    }
    _commit();
  }

  void removePairedDevice(String id) {
    _pairedDevices.removeWhere((d) => d.id == id);
    if (_pairedDevices.every((d) => !d.isConnected) &&
        _appSettings.isLanConnected) {
      _appSettings = _appSettings.copyWith(isLanConnected: false);
    }
    _commit();
  }

  void markAllNotificationsParsed() {
    for (var i = 0; i < _rawNotifications.length; i++) {
      final n = _rawNotifications[i];
      if (!n.isParsed) {
        _rawNotifications[i] = RawNotificationItem(
          id: n.id,
          packageName: n.packageName,
          title: n.title,
          body: n.body,
          receivedAtUtc: n.receivedAtUtc,
          isParsed: true,
        );
      }
    }
    _commit();
  }

  void updateLlmConfig(LlmConfig config) {
    _llmConfig = config;
    _commit();
  }

  void upsertReservation(Reservation reservation) {
    final stamped = reservation.copyWith(updatedAtUtc: _clock());
    final idx = _reservations.indexWhere((r) => r.id == stamped.id);
    if (idx >= 0) {
      _reservations[idx] = stamped;
    } else {
      _reservations.add(stamped);
    }
    _commit();
  }

  bool approveReservation(String id) {
    final idx = _reservations.indexWhere((r) => r.id == id);
    if (idx < 0) return false;
    final prev = _reservations[idx];
    _reservations[idx] = prev.copyWith(
      sourceVersion: SourceVersion.userEdited,
      updatedAtUtc: _clock(),
    );
    _recordChange(
      entityType: 'reservation',
      entityId: id,
      fieldName: 'sourceVersion',
      oldValue: prev.sourceVersion.name,
      newValue: SourceVersion.userEdited.name,
      changedBy: SourceVersion.userEdited,
    );
    _commit();
    return true;
  }

  bool deleteReservation(String id) {
    final idx = _reservations.indexWhere((r) => r.id == id);
    if (idx < 0) return false;
    final prev = _reservations[idx];
    _reservations[idx] = prev.copyWith(isDeleted: true, updatedAtUtc: _clock());
    _recordChange(
      entityType: 'reservation',
      entityId: id,
      fieldName: 'isDeleted',
      oldValue: 'false',
      newValue: 'true',
      changedBy: SourceVersion.userEdited,
    );
    _commit();
    return true;
  }

  void setReminderEnabled(String id, bool enabled) {
    if (_reminderEnabled[id] == enabled) return;
    _reminderEnabled[id] = enabled;
    _commit();
  }

  void upsertLocationVisit(LocationVisit visit) {
    final idx = _locationVisits.indexWhere((v) => v.id == visit.id);
    if (idx >= 0) {
      _locationVisits[idx] = visit;
    } else {
      _locationVisits.add(visit);
    }
    _commit();
  }

  void ingestRawNotifications(Iterable<RawNotificationItem> items) {
    var added = false;
    for (final item in items) {
      if (_rawNotifications.any((n) => n.id == item.id)) continue;
      _rawNotifications.add(item);
      added = true;
    }
    if (added) _commit();
  }

  void ingestLocationVisits(Iterable<LocationVisit> visits) {
    var changed = false;
    for (final visit in visits) {
      final idx = _locationVisits.indexWhere((v) => v.id == visit.id);
      if (idx >= 0) {
        _locationVisits[idx] = visit;
      } else {
        _locationVisits.add(visit);
      }
      changed = true;
    }
    if (changed) _commit();
  }

  Map<String, Object?> buildSyncPayload({
    Map<String, Object?>? integrationSettings,
  }) => {
    'sentAtUtc': _clock().toIso8601String(),
    'activities': _activities.map((a) => a.toJson()).toList(),
    'payments': _payments.map((p) => p.toJson()).toList(),
    'todos': _todos.map((t) => t.toJson()).toList(),
    'reservations': _reservations.map((r) => r.toJson()).toList(),
    'categories': _categories.map((c) => c.toJson()).toList(),
    'subscriptions': _subscriptions.map((s) => s.toJson()).toList(),
    'budgets': _budgets.map((b) => b.toJson()).toList(),
    'debtLoans': _debtLoans.map((d) => d.toJson()).toList(),
    'habitLogs': _habitLogs.map((h) => h.toJson()).toList(),
    'quickNotes': _quickNotes.map((n) => n.toJson()).toList(),
    'routineTemplates': _routineTemplates.map((r) => r.toJson()).toList(),
    'dailyDiaries': _dailyDiaries.map((d) => d.toJson()).toList(),
    'voiceChunks': _voiceChunks.map((c) => c.toJson()).toList(),
    'voiceTranscripts': _voiceTranscripts.map((s) => s.toJson()).toList(),
    'rawNotifications': _rawNotifications.map((n) => n.toJson()).toList(),
    'locationVisits': _locationVisits.map((v) => v.toJson()).toList(),
    'deviceActivitySessions': _deviceActivitySessions
        .map((s) => s.toJson())
        .toList(),
    'reminderEnabled': _reminderEnabled,
    'knownGoogleCalendars': _knownGoogleCalendars
        .map((c) => c.toJson())
        .toList(),
    'selectedGoogleCalendarIds': _selectedGoogleCalendarIds.toList(),
    'hasExplicitGoogleCalendarSelection': _hasExplicitGoogleCalendarSelection,
    'calendarSelectionUpdatedAtUtc': ?_calendarSelectionUpdatedAtUtc
        ?.toUtc()
        .toIso8601String(),
    'selectedGoogleTaskListId': _selectedGoogleTaskListId,
    'llmConfig': _llmConfig.copyWith(hasApiKey: false).toJson(),
    'tombstones': {
      for (final e in _tombstones.entries)
        e.key: e.value.toUtc().toIso8601String(),
    },
    'integrationSettings': ?integrationSettings,
  };

  ({int acceptedCount, int protectedCount}) mergeSyncPayload(
    Map<String, Object?> payload,
  ) {
    var acceptedCount = 0;
    var protectedCount = 0;

    if (TdayStoreSyncHelper.mergeTombstones(
      _tombstones,
      payload['tombstones'],
    )) {
      acceptedCount++;
    }

    final actsRaw = payload['activities'];
    if (actsRaw is List) {
      for (final item in actsRaw.whereType<Map<String, Object?>>()) {
        final incoming = ActivityBlock.fromJson(item);
        final idx = _activities.indexWhere((a) => a.id == incoming.id);
        if (idx < 0) {
          _activities.add(incoming);
          acceptedCount++;
          continue;
        }
        final local = _activities[idx];
        if (local.sourceVersion == SourceVersion.userEdited &&
            incoming.sourceVersion == SourceVersion.aiDraft) {
          protectedCount++;
          continue;
        }
        if (incoming.updatedAtUtc.isAfter(local.updatedAtUtc) ||
            (incoming.isDeleted && !local.isDeleted)) {
          final mergedCloudIds = <String, String>{
            ...local.photoCloudIds,
            ...incoming.photoCloudIds,
          };
          _activities[idx] = incoming.copyWith(photoCloudIds: mergedCloudIds);
          _recordChange(
            entityType: 'activity',
            entityId: incoming.id,
            fieldName: incoming.isDeleted ? 'isDeleted' : 'syncMerge',
            oldValue: local.title,
            newValue: incoming.isDeleted ? 'true' : incoming.title,
            changedBy: incoming.sourceVersion,
          );
          acceptedCount++;
        } else if (incoming.photoCloudIds.isNotEmpty) {
          final mergedCloudIds = <String, String>{
            ...local.photoCloudIds,
            ...incoming.photoCloudIds,
          };
          if (mergedCloudIds.length != local.photoCloudIds.length) {
            _activities[idx] = local.copyWith(photoCloudIds: mergedCloudIds);
            acceptedCount++;
          }
        }
      }
    }

    final payRes = TdayStoreSyncHelper.mergePayments(
      local: _payments,
      raw: payload['payments'],
    );
    acceptedCount += payRes.accepted;
    protectedCount += payRes.protectedCount;

    acceptedCount += TdayStoreSyncHelper.mergeTodos(
      local: _todos,
      raw: payload['todos'],
    );

    final resRaw = payload['reservations'];
    if (resRaw is List) {
      for (final item in resRaw.whereType<Map<String, Object?>>()) {
        final incoming = Reservation.fromJson(item);
        final idx = _reservations.indexWhere((r) => r.id == incoming.id);
        if (idx < 0) {
          _reservations.add(incoming);
          acceptedCount++;
          continue;
        }
        final local = _reservations[idx];
        if (local.sourceVersion == SourceVersion.userEdited &&
            incoming.sourceVersion == SourceVersion.aiDraft) {
          protectedCount++;
          continue;
        }
        final newer =
            incoming.updatedAtUtc != null &&
            (local.updatedAtUtc == null ||
                incoming.updatedAtUtc!.isAfter(local.updatedAtUtc!));
        if (newer || (incoming.isDeleted && !local.isDeleted)) {
          _reservations[idx] = incoming;
          acceptedCount++;
        }
      }
    }

    acceptedCount += TdayStoreSyncHelper.mergeCategories(
      local: _categories,
      raw: payload['categories'],
      tombstones: _tombstones,
    );
    acceptedCount += TdayStoreSyncHelper.mergeSubscriptions(
      local: _subscriptions,
      raw: payload['subscriptions'],
      tombstones: _tombstones,
    );
    acceptedCount += TdayStoreSyncHelper.mergeBudgets(
      local: _budgets,
      raw: payload['budgets'],
      tombstones: _tombstones,
    );
    acceptedCount += TdayStoreSyncHelper.mergeDebtLoans(
      local: _debtLoans,
      raw: payload['debtLoans'],
      tombstones: _tombstones,
    );
    acceptedCount += TdayStoreSyncHelper.mergeHabitLogs(
      local: _habitLogs,
      raw: payload['habitLogs'],
      tombstones: _tombstones,
    );

    final noteRes = TdayStoreSyncHelper.mergeQuickNotes(
      local: _quickNotes,
      raw: payload['quickNotes'],
    );
    acceptedCount += noteRes.accepted;
    protectedCount += noteRes.protectedCount;

    acceptedCount += TdayStoreSyncHelper.mergeRoutineTemplates(
      local: _routineTemplates,
      raw: payload['routineTemplates'],
      tombstones: _tombstones,
    );
    acceptedCount += TdayStoreSyncHelper.mergeDailyDiaries(
      local: _dailyDiaries,
      raw: payload['dailyDiaries'],
      tombstones: _tombstones,
    );
    acceptedCount += TdayStoreSyncHelper.mergeVoiceChunks(
      local: _voiceChunks,
      raw: payload['voiceChunks'],
    );
    acceptedCount += TdayStoreSyncHelper.mergeVoiceTranscripts(
      local: _voiceTranscripts,
      raw: payload['voiceTranscripts'],
    );
    acceptedCount += TdayStoreSyncHelper.mergeKnownGoogleCalendars(
      local: _knownGoogleCalendars,
      raw: payload['knownGoogleCalendars'],
    );

    final notifsRaw = payload['rawNotifications'];
    if (notifsRaw is List) {
      for (final item in notifsRaw.whereType<Map<String, Object?>>()) {
        final incoming = RawNotificationItem.fromJson(item);
        if (!_rawNotifications.any((n) => n.id == incoming.id)) {
          _rawNotifications.add(incoming);
          acceptedCount++;
        }
      }
    }

    final visitsRaw = payload['locationVisits'];
    if (visitsRaw is List) {
      for (final item in visitsRaw.whereType<Map<String, Object?>>()) {
        final incoming = LocationVisit.fromJson(item);
        final idx = _locationVisits.indexWhere((v) => v.id == incoming.id);
        if (idx < 0) {
          _locationVisits.add(incoming);
          acceptedCount++;
        }
      }
    }

    acceptedCount += TdayStoreSyncHelper.mergeDeviceActivitySessions(
      local: _deviceActivitySessions,
      raw: payload['deviceActivitySessions'],
    );

    final remRaw = payload['reminderEnabled'];
    if (remRaw is Map) {
      for (final entry in remRaw.entries) {
        if (entry.key is String && entry.value is bool) {
          final k = entry.key as String;
          final v = entry.value as bool;
          if (_reminderEnabled[k] != v) {
            _reminderEnabled[k] = v;
            acceptedCount++;
          }
        }
      }
    }

    final remoteSelTimeRaw = payload['calendarSelectionUpdatedAtUtc'];
    final remoteSelTime = remoteSelTimeRaw is String
        ? DateTime.tryParse(remoteSelTimeRaw)?.toUtc()
        : null;
    final remoteHasExplicit =
        payload['hasExplicitGoogleCalendarSelection'] as bool? ?? false;
    final remoteSelIds = payload['selectedGoogleCalendarIds'];
    final shouldApplyCalSelection =
        remoteSelIds is List &&
        (remoteHasExplicit || !_hasExplicitGoogleCalendarSelection) &&
        (remoteSelTime == null && !_hasExplicitGoogleCalendarSelection ||
            (remoteSelTime != null &&
                (_calendarSelectionUpdatedAtUtc == null ||
                    remoteSelTime.isAfter(_calendarSelectionUpdatedAtUtc!))));
    if (shouldApplyCalSelection) {
      _selectedGoogleCalendarIds
        ..clear()
        ..addAll(remoteSelIds.whereType<String>());
      _hasExplicitGoogleCalendarSelection = remoteHasExplicit;
      if (remoteSelTime != null) {
        _calendarSelectionUpdatedAtUtc = remoteSelTime;
      }
      acceptedCount++;
    }

    final remoteTaskList = payload['selectedGoogleTaskListId'];
    if (remoteTaskList is String &&
        remoteTaskList.isNotEmpty &&
        _selectedGoogleTaskListId == '@default' &&
        remoteTaskList != '@default') {
      _selectedGoogleTaskListId = remoteTaskList;
      acceptedCount++;
    }

    final remoteLlmRaw = payload['llmConfig'];
    if (remoteLlmRaw is Map<String, Object?>) {
      final remoteLlm = LlmConfig.fromJson(remoteLlmRaw);
      final localConsent = _llmConfig.cloudConsentAtUtc;
      final remoteConsent = remoteLlm.cloudConsentAtUtc;
      if (remoteConsent != null &&
          (localConsent == null || remoteConsent.isAfter(localConsent))) {
        _llmConfig = _llmConfig.copyWith(
          isLocalOnly: remoteLlm.isLocalOnly,
          provider: remoteLlm.provider,
          cloudProvider: remoteLlm.cloudProvider,
          cloudModel: remoteLlm.cloudModel,
          cloudConsentAtUtc: remoteConsent,
        );
        acceptedCount++;
      }
    }

    if (acceptedCount > 0) {
      _commit();
    }
    return (acceptedCount: acceptedCount, protectedCount: protectedCount);
  }

  Map<String, Object?> toJson() => {
    'schemaVersion': 3,
    'themeMode': _themeMode.name,
    'appSettings': _appSettings.toJson(),
    'llmConfig': _llmConfig.toJson(),
    'categories': _categories.map((c) => c.toJson()).toList(),
    'activities': _activities.map((a) => a.toJson()).toList(),
    'payments': _payments.map((p) => p.toJson()).toList(),
    'subscriptions': _subscriptions.map((s) => s.toJson()).toList(),
    'budgets': _budgets.map((b) => b.toJson()).toList(),
    'debtLoans': _debtLoans.map((d) => d.toJson()).toList(),
    'todos': _todos.map((t) => t.toJson()).toList(),
    'habitLogs': _habitLogs.map((h) => h.toJson()).toList(),
    'quickNotes': _quickNotes.map((n) => n.toJson()).toList(),
    'routineTemplates': _routineTemplates.map((r) => r.toJson()).toList(),
    'rawNotifications': _rawNotifications.map((n) => n.toJson()).toList(),
    'changeLogs': _changeLogs.map((c) => c.toJson()).toList(),
    'pairedDevices': _pairedDevices.map((d) => d.toJson()).toList(),
    'ragChunks': _ragChunks.map((r) => r.toJson()).toList(),
    'reservations': _reservations.map((r) => r.toJson()).toList(),
    'locationVisits': _locationVisits.map((v) => v.toJson()).toList(),
    'deviceActivitySessions': _deviceActivitySessions
        .map((s) => s.toJson())
        .toList(),
    'pendingSleepCandidates': _pendingSleepCandidates
        .map((c) => c.toJson())
        .toList(),
    'dismissedSleepCandidateIds': _dismissedSleepCandidateIds.toList(),
    'dailyDiaries': _dailyDiaries.map((d) => d.toJson()).toList(),
    'voiceChunks': _voiceChunks.map((c) => c.toJson()).toList(),
    'voiceTranscripts': _voiceTranscripts.map((s) => s.toJson()).toList(),
    'reminderEnabled': _reminderEnabled,
    // --- Google sync ---
    'processedGmailIds': _processedGmailIds.toList(),
    'dirtyScheduleIds': _dirtyScheduleIds.toList(),
    'pendingGoogleOps': _pendingGoogleOps,
    'googleCalendarSyncToken': googleCalendarSyncToken,
    'googleCalendarSyncTokens': _googleCalendarSyncTokens,
    'selectedGoogleCalendarId': selectedGoogleCalendarId,
    'selectedGoogleCalendarIds': _selectedGoogleCalendarIds.toList(),
    'hasExplicitGoogleCalendarSelection': _hasExplicitGoogleCalendarSelection,
    if (_calendarSelectionUpdatedAtUtc != null)
      'calendarSelectionUpdatedAtUtc': _calendarSelectionUpdatedAtUtc!
          .toUtc()
          .toIso8601String(),
    'tombstones': {
      for (final e in _tombstones.entries)
        e.key: e.value.toUtc().toIso8601String(),
    },
    'knownGoogleCalendars': _knownGoogleCalendars
        .map((c) => c.toJson())
        .toList(),
    'selectedGoogleTaskListId': _selectedGoogleTaskListId,
    'lastGoogleSyncAtUtc': _lastGoogleSyncAtUtc?.toIso8601String(),
  };

  void loadFromJson(Map<String, Object?> json) {
    final themeName = json['themeMode'] as String?;
    if (themeName != null) {
      _themeMode = ThemeMode.values.firstWhere(
        (m) => m.name == themeName,
        orElse: () => ThemeMode.system,
      );
    }
    final settingsRaw = json['appSettings'];
    if (settingsRaw is Map<String, Object?>) {
      _appSettings = AppSettings.fromJson(settingsRaw);
    }
    final llmRaw = json['llmConfig'];
    if (llmRaw is Map<String, Object?>) {
      _llmConfig = LlmConfig.fromJson(llmRaw);
    }
    final catsRaw = json['categories'];
    if (catsRaw is List) {
      _categories
        ..clear()
        ..addAll(
          catsRaw.whereType<Map<String, Object?>>().map(Category.fromJson),
        );
    }
    if (_categories.isEmpty) {
      _categories.addAll(TdaySeedData.categories());
    }
    final actsRaw = json['activities'];
    if (actsRaw is List) {
      _activities
        ..clear()
        ..addAll(
          actsRaw.whereType<Map<String, Object?>>().map(ActivityBlock.fromJson),
        );
    }
    final paysRaw = json['payments'];
    if (paysRaw is List) {
      _payments
        ..clear()
        ..addAll(
          paysRaw.whereType<Map<String, Object?>>().map(PaymentLog.fromJson),
        );
    }
    final subsRaw = json['subscriptions'];
    if (subsRaw is List) {
      _subscriptions
        ..clear()
        ..addAll(
          subsRaw.whereType<Map<String, Object?>>().map(Subscription.fromJson),
        );
    }
    final budsRaw = json['budgets'];
    if (budsRaw is List) {
      _budgets
        ..clear()
        ..addAll(
          budsRaw.whereType<Map<String, Object?>>().map(Budget.fromJson),
        );
    }
    final debtLoansRaw = json['debtLoans'];
    if (debtLoansRaw is List) {
      _debtLoans
        ..clear()
        ..addAll(
          debtLoansRaw.whereType<Map<String, Object?>>().map(
            DebtLoanRecord.fromJson,
          ),
        );
    }
    final todosRaw = json['todos'];
    if (todosRaw is List) {
      _todos
        ..clear()
        ..addAll(
          todosRaw.whereType<Map<String, Object?>>().map(TodoSchedule.fromJson),
        );
    }
    final habitsRaw = json['habitLogs'];
    if (habitsRaw is List) {
      _habitLogs
        ..clear()
        ..addAll(
          habitsRaw.whereType<Map<String, Object?>>().map(HabitLog.fromJson),
        );
    }
    final notesRaw = json['quickNotes'];
    if (notesRaw is List) {
      _quickNotes
        ..clear()
        ..addAll(
          notesRaw.whereType<Map<String, Object?>>().map(QuickNote.fromJson),
        );
    }
    final routinesRaw = json['routineTemplates'];
    if (routinesRaw is List) {
      _routineTemplates
        ..clear()
        ..addAll(
          routinesRaw.whereType<Map<String, Object?>>().map(
            RoutineTemplate.fromJson,
          ),
        );
    }
    final notifsRaw = json['rawNotifications'];
    if (notifsRaw is List) {
      _rawNotifications
        ..clear()
        ..addAll(
          notifsRaw.whereType<Map<String, Object?>>().map(
            RawNotificationItem.fromJson,
          ),
        );
    }
    final changesRaw = json['changeLogs'];
    if (changesRaw is List) {
      _changeLogs
        ..clear()
        ..addAll(
          changesRaw.whereType<Map<String, Object?>>().map(ChangeLog.fromJson),
        );
    }
    final devicesRaw = json['pairedDevices'];
    if (devicesRaw is List) {
      _pairedDevices
        ..clear()
        ..addAll(
          devicesRaw.whereType<Map<String, Object?>>().map(
            PairedDevice.fromJson,
          ),
        );
    }
    final chunksRaw = json['ragChunks'];
    if (chunksRaw is List) {
      _ragChunks
        ..clear()
        ..addAll(
          chunksRaw.whereType<Map<String, Object?>>().map(RagChunk.fromJson),
        );
    }
    final resRaw = json['reservations'];
    if (resRaw is List) {
      _reservations
        ..clear()
        ..addAll(
          resRaw.whereType<Map<String, Object?>>().map(Reservation.fromJson),
        );
    }
    final visitsRaw = json['locationVisits'];
    if (visitsRaw is List) {
      _locationVisits
        ..clear()
        ..addAll(
          visitsRaw.whereType<Map<String, Object?>>().map(
            LocationVisit.fromJson,
          ),
        );
    }
    final telemetryRaw = json['deviceActivitySessions'];
    if (telemetryRaw is List) {
      _deviceActivitySessions
        ..clear()
        ..addAll(
          telemetryRaw.whereType<Map<String, Object?>>().map(
            DeviceActivitySession.fromJson,
          ),
        );
    }
    final sleepRaw = json['pendingSleepCandidates'];
    if (sleepRaw is List) {
      _pendingSleepCandidates
        ..clear()
        ..addAll(
          sleepRaw.whereType<Map<String, Object?>>().map(
            SleepCandidate.fromJson,
          ),
        );
    }
    final dismissedSleepRaw = json['dismissedSleepCandidateIds'];
    if (dismissedSleepRaw is List) {
      _dismissedSleepCandidateIds
        ..clear()
        ..addAll(dismissedSleepRaw.whereType<String>());
    }
    final diariesRaw = json['dailyDiaries'];
    if (diariesRaw is List) {
      _dailyDiaries
        ..clear()
        ..addAll(
          diariesRaw.whereType<Map<String, Object?>>().map(DailyDiary.fromJson),
        );
    }
    final voiceChunksRaw = json['voiceChunks'];
    if (voiceChunksRaw is List) {
      _voiceChunks
        ..clear()
        ..addAll(
          voiceChunksRaw.whereType<Map<String, Object?>>().map(
            VoiceCaptureChunk.fromJson,
          ),
        );
    }
    final voiceTranscriptsRaw = json['voiceTranscripts'];
    if (voiceTranscriptsRaw is List) {
      _voiceTranscripts
        ..clear()
        ..addAll(
          voiceTranscriptsRaw.whereType<Map<String, Object?>>().map(
            VoiceTranscriptSegment.fromJson,
          ),
        );
    }
    final remRaw = json['reminderEnabled'];
    if (remRaw is Map) {
      _reminderEnabled
        ..clear()
        ..addEntries(
          remRaw.entries
              .where((e) => e.key is String && e.value is bool)
              .map((e) => MapEntry(e.key as String, e.value as bool)),
        );
    }
    // --- Google sync ---
    final gmailIdsRaw = json['processedGmailIds'];
    if (gmailIdsRaw is List) {
      _processedGmailIds
        ..clear()
        ..addAll(gmailIdsRaw.whereType<String>());
    }
    final dirtyIdsRaw = json['dirtyScheduleIds'];
    if (dirtyIdsRaw is List) {
      _dirtyScheduleIds
        ..clear()
        ..addAll(dirtyIdsRaw.whereType<String>());
    }
    final pendingRaw = json['pendingGoogleOps'];
    if (pendingRaw is List) {
      _pendingGoogleOps
        ..clear()
        ..addAll(pendingRaw.whereType<Map<String, Object?>>());
    }
    final selectedIdsRaw = json['selectedGoogleCalendarIds'];
    if (selectedIdsRaw is List) {
      _selectedGoogleCalendarIds
        ..clear()
        ..addAll(selectedIdsRaw.whereType<String>());
      _hasExplicitGoogleCalendarSelection =
          json['hasExplicitGoogleCalendarSelection'] as bool? ?? true;
    } else {
      final legacyId = json['selectedGoogleCalendarId'] as String? ?? 'primary';
      _selectedGoogleCalendarIds
        ..clear()
        ..add(legacyId);
      _hasExplicitGoogleCalendarSelection =
          json['hasExplicitGoogleCalendarSelection'] as bool? ?? false;
    }
    _googleCalendarSyncTokens.clear();
    final tokensRaw = json['googleCalendarSyncTokens'];
    if (tokensRaw is Map) {
      for (final entry in tokensRaw.entries) {
        if (entry.key is String && entry.value is String) {
          _googleCalendarSyncTokens[entry.key as String] =
              entry.value as String;
        }
      }
    } else {
      final legacyToken = json['googleCalendarSyncToken'] as String?;
      if (legacyToken != null && _selectedGoogleCalendarIds.isNotEmpty) {
        _googleCalendarSyncTokens[_selectedGoogleCalendarIds.first] =
            legacyToken;
      }
    }
    _selectedGoogleTaskListId =
        json['selectedGoogleTaskListId'] as String? ?? '@default';
    final knownCalsRaw = json['knownGoogleCalendars'];
    if (knownCalsRaw is List) {
      _knownGoogleCalendars
        ..clear()
        ..addAll(
          knownCalsRaw.whereType<Map<String, Object?>>().map(
            GoogleCalendarInfo.fromJson,
          ),
        );
    }
    final lastSyncRaw = json['lastGoogleSyncAtUtc'] as String?;
    _lastGoogleSyncAtUtc = lastSyncRaw == null
        ? null
        : DateTime.tryParse(lastSyncRaw);
    final selUpdatedRaw = json['calendarSelectionUpdatedAtUtc'] as String?;
    _calendarSelectionUpdatedAtUtc = selUpdatedRaw == null
        ? null
        : DateTime.tryParse(selUpdatedRaw)?.toUtc();
    _tombstones.clear();
    TdayStoreSyncHelper.mergeTombstones(_tombstones, json['tombstones']);
    notifyListeners();
  }

  void _recordChange({
    required String entityType,
    required String entityId,
    required String fieldName,
    required String oldValue,
    required String newValue,
    required SourceVersion changedBy,
  }) {
    _changeLogs.insert(
      0,
      ChangeLog(
        id: 'chg_${_clock().microsecondsSinceEpoch}_${_changeLogs.length}',
        entityType: entityType,
        entityId: entityId,
        fieldName: fieldName,
        oldValue: oldValue,
        newValue: newValue,
        changedBy: changedBy,
        changedAtUtc: _clock(),
      ),
    );
  }

  // --- Daily diary ---
  final List<DailyDiary> _dailyDiaries = [];

  List<DailyDiary> get dailyDiaries => List.unmodifiable(_dailyDiaries);

  DailyDiary? diaryForDate(String dateKey) {
    for (final d in _dailyDiaries) {
      if (d.dateKey == dateKey) return d;
    }
    return null;
  }

  void saveDailyDiary(DailyDiary diary) {
    _tombstones.remove('diary:${diary.dateKey}');
    final idx = _dailyDiaries.indexWhere((d) => d.dateKey == diary.dateKey);
    if (idx >= 0) {
      final existing = _dailyDiaries[idx];
      if (existing.isUserEdited && !diary.isUserEdited) {
        _dailyDiaries[idx] = existing.copyWith(
          pendingAiDraftText: diary.text,
          sourceFingerprint: diary.sourceFingerprint,
        );
      } else {
        _dailyDiaries[idx] = diary;
      }
    } else {
      _dailyDiaries.insert(0, diary);
    }
    _commit();
  }

  void deleteDailyDiary(String dateKey) {
    _dailyDiaries.removeWhere((d) => d.dateKey == dateKey);
    _tombstones['diary:$dateKey'] = _clock();
    _commit();
  }

  // --- Voice lifelog chunks & transcripts ---
  final List<VoiceCaptureChunk> _voiceChunks = [];
  final List<VoiceTranscriptSegment> _voiceTranscripts = [];

  List<VoiceCaptureChunk> get voiceChunks =>
      List.unmodifiable(_voiceChunks.where((c) => !c.isDeleted));

  List<VoiceCaptureChunk> get allVoiceChunks => List.unmodifiable(_voiceChunks);

  List<VoiceTranscriptSegment> get voiceTranscripts =>
      List.unmodifiable(_voiceTranscripts.where((s) => !s.isDeleted));

  void upsertVoiceChunk(VoiceCaptureChunk chunk) {
    final idx = _voiceChunks.indexWhere((c) => c.id == chunk.id);
    if (idx >= 0) {
      _voiceChunks[idx] = chunk;
    } else {
      _voiceChunks.add(chunk);
    }
    _commit();
  }

  void upsertVoiceTranscript(VoiceTranscriptSegment segment) {
    final idx = _voiceTranscripts.indexWhere((s) => s.id == segment.id);
    if (idx >= 0) {
      _voiceTranscripts[idx] = segment;
    } else {
      _voiceTranscripts.add(segment);
    }
    _commit();
  }

  void markVoiceChunkTranscribed(String chunkId, DateTime transcribedAtUtc) {
    final idx = _voiceChunks.indexWhere((c) => c.id == chunkId);
    if (idx < 0) return;
    final existing = _voiceChunks[idx];
    _voiceChunks[idx] = existing.copyWith(
      transcribedAtUtc: existing.transcribedAtUtc ?? transcribedAtUtc.toUtc(),
      syncState: existing.isDeleted
          ? VoiceSyncState.revoked
          : VoiceSyncState.transcribed,
      updatedAtUtc: _clock(),
    );
    _commit();
  }

  void revokeVoiceChunks(List<String> chunkIds) {
    final now = _clock();
    var changed = false;
    for (var i = 0; i < _voiceChunks.length; i++) {
      if (chunkIds.contains(_voiceChunks[i].id)) {
        _voiceChunks[i] = _voiceChunks[i].copyWith(
          isDeleted: true,
          syncState: VoiceSyncState.revoked,
          updatedAtUtc: now,
        );
        changed = true;
      }
    }
    for (var i = 0; i < _voiceTranscripts.length; i++) {
      if (chunkIds.contains(_voiceTranscripts[i].chunkId)) {
        _voiceTranscripts[i] = VoiceTranscriptSegment(
          id: _voiceTranscripts[i].id,
          chunkId: _voiceTranscripts[i].chunkId,
          dateKey: _voiceTranscripts[i].dateKey,
          startedAtUtc: _voiceTranscripts[i].startedAtUtc,
          endedAtUtc: _voiceTranscripts[i].endedAtUtc,
          startOffsetMs: _voiceTranscripts[i].startOffsetMs,
          endOffsetMs: _voiceTranscripts[i].endOffsetMs,
          text: '',
          isDeleted: true,
          updatedAtUtc: now,
        );
        changed = true;
      }
    }
    if (changed) _commit();
  }
}
