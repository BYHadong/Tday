import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../domain/domain.dart';
import '../utils/utils.dart';
import 'seed_data.dart';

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

/// Reactive central store for Tday lifelog data, persistence, and UI state.
class TdayStore extends ChangeNotifier {
  TdayStore({Clock? clock, bool seed = true, this.onPersist})
    : _clock = clock ?? defaultClock {
    if (seed) {
      loadSampleSeedData(notify: false);
    }
  }

  final Clock _clock;
  final Future<void> Function(Map<String, Object?>)? onPersist;

  UiStateMode _uiStateMode = UiStateMode.content;
  ThemeMode _themeMode = ThemeMode.system;
  LlmConfig _llmConfig = const LlmConfig();
  AppSettings _appSettings = const AppSettings();

  final List<Category> _categories = [];
  final List<ActivityBlock> _activities = [];
  final List<PaymentLog> _payments = [];
  final List<Subscription> _subscriptions = [];
  final List<Budget> _budgets = [];
  final List<TodoSchedule> _todos = [];
  final List<HabitLog> _habitLogs = [];
  final List<QuickNote> _quickNotes = [];
  final List<RoutineTemplate> _routineTemplates = [];
  final List<RawNotificationItem> _rawNotifications = [];
  final List<ChangeLog> _changeLogs = [];
  final List<PairedDevice> _pairedDevices = [];
  final List<RagChunk> _ragChunks = [];

  UiStateMode get uiStateMode => _uiStateMode;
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

  Map<String, Category> get categoriesById => {
    for (final c in _categories) c.id: c,
  };

  void _commit() {
    notifyListeners();
    final hook = onPersist;
    if (hook != null) {
      unawaited(hook(toJson()));
    }
  }

  void setUiStateMode(UiStateMode mode) {
    if (_uiStateMode == mode) return;
    _uiStateMode = mode;
    notifyListeners();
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
    if (notify) _commit();
  }

  /// Wipes all user data while preserving vault & onboarding flags.
  void wipeAllData() {
    _activities.clear();
    _payments.clear();
    _subscriptions.clear();
    _budgets.clear();
    _todos.clear();
    _habitLogs.clear();
    _quickNotes.clear();
    _routineTemplates.clear();
    _rawNotifications.clear();
    _changeLogs.clear();
    _pairedDevices.clear();
    _ragChunks.clear();
    _appSettings = _appSettings.copyWith(
      pinCodeHash: null,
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
    final idx = _payments.indexWhere((p) => p.id == payment.id);
    if (idx == -1) {
      _payments.add(payment);
      _commit();
      return true;
    }
    final existing = _payments[idx];
    if (existing.sourceVersion == SourceVersion.userEdited &&
        payment.sourceVersion == SourceVersion.aiDraft) {
      return false;
    }
    _recordChange(
      entityType: 'PaymentLog',
      entityId: payment.id,
      fieldName: 'amount',
      oldValue: existing.amount.toString(),
      newValue: payment.amount.toString(),
      changedBy: payment.sourceVersion,
    );
    _payments[idx] = payment;
    _commit();
    return true;
  }

  void deletePayment(String id) {
    final idx = _payments.indexWhere((p) => p.id == id);
    if (idx == -1 || _payments[idx].isDeleted) return;
    _payments[idx] = _payments[idx].copyWith(isDeleted: true);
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

  void upsertSubscription(Subscription sub) {
    final idx = _subscriptions.indexWhere((s) => s.id == sub.id);
    if (idx == -1) {
      _subscriptions.add(sub);
    } else {
      _subscriptions[idx] = sub;
    }
    _commit();
  }

  void deleteSubscription(String id) {
    _subscriptions.removeWhere((s) => s.id == id);
    _commit();
  }

  void upsertBudget(Budget budget) {
    final idx = _budgets.indexWhere((b) => b.id == budget.id);
    if (idx == -1) {
      _budgets.add(budget);
    } else {
      _budgets[idx] = budget;
    }
    _commit();
  }

  void deleteBudget(String id) {
    _budgets.removeWhere((b) => b.id == id);
    _commit();
  }

  void upsertTodo(TodoSchedule todo) {
    final idx = _todos.indexWhere((t) => t.id == todo.id);
    if (idx == -1) {
      _todos.add(todo);
    } else {
      _todos[idx] = todo;
    }
    _commit();
  }

  void deleteTodo(String id) {
    final idx = _todos.indexWhere((t) => t.id == id);
    if (idx == -1 || _todos[idx].isDeleted) return;
    _todos[idx] = _todos[idx].copyWith(isDeleted: true);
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
    _todos[idx] = _todos[idx].copyWith(isCompleted: !_todos[idx].isCompleted);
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
    final idx = _routineTemplates.indexWhere((r) => r.id == template.id);
    if (idx == -1) {
      _routineTemplates.add(template);
    } else {
      _routineTemplates[idx] = template;
    }
    _commit();
  }

  void deleteRoutineTemplate(String id) {
    _routineTemplates.removeWhere((r) => r.id == id);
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
    _quickNotes.add(
      QuickNote(
        id: 'note_${_clock().microsecondsSinceEpoch}',
        content: trimmed,
        createdAtUtc: _clock(),
        amount: amount,
        mood: mood,
        receiptPath: receiptPath,
      ),
    );
    _commit();
  }

  void deleteQuickNote(String id) {
    final idx = _quickNotes.indexWhere((n) => n.id == id);
    if (idx == -1) return;
    _quickNotes[idx] = _quickNotes[idx].copyWith(isDeleted: true);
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
        _activities[idx] = _activities[idx].copyWith(isDeleted: false);
      } else if (log.fieldName == 'title') {
        _activities[idx] = _activities[idx].copyWith(title: log.oldValue);
      }
      _commit();
      return true;
    }

    if (log.entityType == 'PaymentLog') {
      final idx = _payments.indexWhere((p) => p.id == log.entityId);
      if (idx == -1) return false;
      if (log.fieldName == 'isDeleted') {
        _payments[idx] = _payments[idx].copyWith(isDeleted: false);
      } else if (log.fieldName == 'amount') {
        final oldAmount = int.tryParse(log.oldValue);
        if (oldAmount == null) return false;
        _payments[idx] = _payments[idx].copyWith(amount: oldAmount);
      }
      _commit();
      return true;
    }

    if (log.entityType == 'TodoSchedule') {
      final idx = _todos.indexWhere((t) => t.id == log.entityId);
      if (idx == -1) return false;
      if (log.fieldName == 'isDeleted') {
        _todos[idx] = _todos[idx].copyWith(isDeleted: false);
      }
      _commit();
      return true;
    }
    return false;
  }

  List<List<PaymentLog>> findDuplicatePayments() {
    final groups = <String, List<PaymentLog>>{};
    for (final p in payments) {
      final key =
          '${p.timestampUtc.toIso8601String()}|${p.amount}|${p.merchant}';
      groups.putIfAbsent(key, () => []).add(p);
    }
    return groups.values.where((g) => g.length > 1).toList();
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
    final spent = payments
        .where(
          (p) =>
              p.categoryId == categoryId &&
              formatDateKey(p.timestampUtc.toLocal()).startsWith(monthKey),
        )
        .fold<int>(0, (sum, p) => sum + p.effectiveAmount);
    return BudgetProgress(spent: spent, limit: budget?.limitAmount ?? 0);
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
        .fold<int>(0, (s, sub) => s + sub.amount);
    return BudgetProgress(spent: paymentSpend + subSpend, limit: limit);
  }

  List<LeakInsight> leakInsights() {
    final insights = <LeakInsight>[];
    final cafeSpend = payments
        .where((p) => p.categoryId == 'cat_cafe')
        .fold<int>(0, (s, p) => s + p.effectiveAmount);
    if (cafeSpend > 0) {
      insights.add(
        LeakInsight(
          id: 'leak_cafe',
          title: '오후 카페 지출 집중',
          description: '근무·학습 블록 직후 카페 지출이 반복되고 있습니다.',
          impactAmount: cafeSpend,
        ),
      );
    }
    final activeSubs = _subscriptions.where((s) => s.isActive).toList();
    final subTotal = activeSubs.fold<int>(0, (s, sub) => s + sub.amount);
    if (subTotal > 0) {
      insights.add(
        LeakInsight(
          id: 'leak_sub',
          title: '고정 구독 점검',
          description: '활성 구독 ${activeSubs.length}건의 월간 고정 지출입니다.',
          impactAmount: subTotal,
        ),
      );
    }
    return insights;
  }

  List<RagChunk> buildLiveSearchCorpus() {
    final chunks = <RagChunk>[..._ragChunks];
    for (final a in activities) {
      chunks.add(
        RagChunk(
          id: 'live_act_${a.id}',
          sourceType: 'activity',
          sourceId: a.id,
          dateKey: formatDateKey(a.startUtc.toLocal()),
          text: '${a.title} ${a.note}'.trim(),
        ),
      );
    }
    for (final p in payments) {
      chunks.add(
        RagChunk(
          id: 'live_pay_${p.id}',
          sourceType: 'payment',
          sourceId: p.id,
          dateKey: formatDateKey(p.timestampUtc.toLocal()),
          text: '${p.merchant} ${formatKrw(p.effectiveAmount)} ${p.memo}'
              .trim(),
        ),
      );
    }
    for (final n in quickNotes) {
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
    return chunks;
  }

  String answerNaturalQuery(String query) {
    final hits = const HybridSearchEngine().search(
      query: query,
      chunks: buildLiveSearchCorpus(),
      limit: 3,
    );
    if (hits.isEmpty) {
      return '"$query"와 일치하는 로컬 기록을 찾지 못했습니다.';
    }
    final summary = hits
        .map((h) => '• [${h.chunk.dateKey}] ${h.chunk.text}')
        .join('\n');
    return '로컬 기록 ${hits.length}건을 찾았습니다:\n$summary';
  }

  void upsertCategory(Category category) {
    final idx = _categories.indexWhere((c) => c.id == category.id);
    if (idx == -1) {
      _categories.add(category);
    } else {
      _categories[idx] = category;
    }
    _commit();
  }

  void updateLlmConfig(LlmConfig config) {
    _llmConfig = config;
    _commit();
  }

  Map<String, Object?> toJson() => {
    'themeMode': _themeMode.name,
    'appSettings': _appSettings.toJson(),
    'activities': [
      for (final a in _activities)
        {
          'id': a.id,
          'title': a.title,
          'startUtc': a.startUtc.toIso8601String(),
          'endUtc': a.endUtc.toIso8601String(),
          'categoryId': a.categoryId,
          'note': a.note,
          'sourceVersion': a.sourceVersion.name,
          'isDeleted': a.isDeleted,
          'updatedAtUtc': a.updatedAtUtc.toIso8601String(),
        },
    ],
    'payments': [
      for (final p in _payments)
        {
          'id': p.id,
          'timestampUtc': p.timestampUtc.toIso8601String(),
          'amount': p.amount,
          'merchant': p.merchant,
          'categoryId': p.categoryId,
          'isCancelled': p.isCancelled,
          'refundedAmount': p.refundedAmount,
          'myShareAmount': p.myShareAmount,
          'isDeleted': p.isDeleted,
        },
    ],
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
    final actsRaw = json['activities'];
    if (actsRaw is List) {
      _activities.clear();
      for (final item in actsRaw.whereType<Map<String, Object?>>()) {
        _activities.add(
          ActivityBlock(
            id: item['id'] as String? ?? '',
            title: item['title'] as String? ?? '',
            startUtc: DateTime.parse(item['startUtc'] as String),
            endUtc: DateTime.parse(item['endUtc'] as String),
            categoryId: item['categoryId'] as String? ?? 'cat_work',
            note: item['note'] as String? ?? '',
            isDeleted: item['isDeleted'] as bool? ?? false,
            updatedAtUtc: DateTime.parse(item['updatedAtUtc'] as String),
          ),
        );
      }
    }
    final paysRaw = json['payments'];
    if (paysRaw is List) {
      _payments.clear();
      for (final item in paysRaw.whereType<Map<String, Object?>>()) {
        _payments.add(
          PaymentLog(
            id: item['id'] as String? ?? '',
            timestampUtc: DateTime.parse(item['timestampUtc'] as String),
            amount: item['amount'] as int? ?? 0,
            merchant: item['merchant'] as String? ?? '',
            categoryId: item['categoryId'] as String? ?? 'cat_food',
            isCancelled: item['isCancelled'] as bool? ?? false,
            refundedAmount: item['refundedAmount'] as int? ?? 0,
            myShareAmount: item['myShareAmount'] as int?,
            isDeleted: item['isDeleted'] as bool? ?? false,
          ),
        );
      }
    }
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
}
