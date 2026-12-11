import 'package:flutter/foundation.dart' hide Category;
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../domain/domain.dart';
import '../utils/utils.dart';
import 'seed_data.dart';

/// Budget utilization summary for a category and month.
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

/// Reactive central store for Tday lifelog data and UI state simulation.
class TdayStore extends ChangeNotifier {
  TdayStore({Clock? clock, bool seed = true}) : _clock = clock ?? defaultClock {
    if (seed) {
      final now = _clock();
      _categories.addAll(TdaySeedData.categories());
      _activities.addAll(TdaySeedData.activities(now));
      _payments.addAll(TdaySeedData.payments(now));
      _subscriptions.addAll(TdaySeedData.subscriptions(now));
      _budgets.addAll(TdaySeedData.budgets(now));
      _todos.addAll(TdaySeedData.todos(now));
      _pairedDevices.addAll(TdaySeedData.pairedDevices(now));
      _ragChunks.addAll(TdaySeedData.ragChunks(now));
    }
  }

  final Clock _clock;

  UiStateMode _uiStateMode = UiStateMode.content;
  ThemeMode _themeMode = ThemeMode.system;
  LlmConfig _llmConfig = const LlmConfig();

  final List<Category> _categories = [];
  final List<ActivityBlock> _activities = [];
  final List<PaymentLog> _payments = [];
  final List<Subscription> _subscriptions = [];
  final List<Budget> _budgets = [];
  final List<TodoSchedule> _todos = [];
  final List<HabitLog> _habitLogs = [];
  final List<QuickNote> _quickNotes = [];
  final List<ChangeLog> _changeLogs = [];
  final List<PairedDevice> _pairedDevices = [];
  final List<RagChunk> _ragChunks = [];

  UiStateMode get uiStateMode => _uiStateMode;
  ThemeMode get themeMode => _themeMode;
  LlmConfig get llmConfig => _llmConfig;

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
  List<ChangeLog> get changeLogs => List.unmodifiable(_changeLogs);
  List<PairedDevice> get pairedDevices => List.unmodifiable(_pairedDevices);
  List<RagChunk> get ragChunks => List.unmodifiable(_ragChunks);

  Map<String, Category> get categoriesById => {
    for (final c in _categories) c.id: c,
  };

  void setUiStateMode(UiStateMode mode) {
    if (_uiStateMode == mode) return;
    _uiStateMode = mode;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
  }

  /// Inserts or updates [block], preserving `userEdited` over `aiDraft`.
  bool upsertActivity(ActivityBlock block) {
    final idx = _activities.indexWhere((a) => a.id == block.id);
    if (idx == -1) {
      _activities.add(block);
      notifyListeners();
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
    notifyListeners();
    return true;
  }

  /// Soft-deletes an activity block using a tombstone flag.
  void deleteActivity(String id) {
    final idx = _activities.indexWhere((a) => a.id == id);
    if (idx == -1) return;
    final existing = _activities[idx];
    if (existing.isDeleted) return;
    _activities[idx] = existing.copyWith(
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
    notifyListeners();
  }

  /// Inserts or updates [payment], preserving `userEdited` over `aiDraft`.
  bool upsertPayment(PaymentLog payment) {
    final idx = _payments.indexWhere((p) => p.id == payment.id);
    if (idx == -1) {
      _payments.add(payment);
      notifyListeners();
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
    notifyListeners();
    return true;
  }

  /// Soft-deletes a payment log using a tombstone flag.
  void deletePayment(String id) {
    final idx = _payments.indexWhere((p) => p.id == id);
    if (idx == -1) return;
    final existing = _payments[idx];
    if (existing.isDeleted) return;
    _payments[idx] = existing.copyWith(isDeleted: true);
    _recordChange(
      entityType: 'PaymentLog',
      entityId: id,
      fieldName: 'isDeleted',
      oldValue: 'false',
      newValue: 'true',
      changedBy: SourceVersion.userEdited,
    );
    notifyListeners();
  }

  /// Reverts a recorded [ChangeLog] entry when possible.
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
      notifyListeners();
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
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Finds groups of active payments sharing `(timestampUtc, amount, merchant)`.
  List<List<PaymentLog>> findDuplicatePayments() {
    final groups = <String, List<PaymentLog>>{};
    for (final p in payments) {
      final key =
          '${p.timestampUtc.toIso8601String()}|${p.amount}|${p.merchant}';
      groups.putIfAbsent(key, () => []).add(p);
    }
    return groups.values.where((g) => g.length > 1).toList();
  }

  /// Merges duplicate payments by tombstoning [removeIds].
  void mergeDuplicatePayments(String keepId, List<String> removeIds) {
    for (final id in removeIds) {
      if (id != keepId) {
        deletePayment(id);
      }
    }
  }

  /// Computes spent vs limit for [categoryId] in [monthKey] (`YYYY-MM`).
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

  /// Generates 3-axis cross-analysis leak insights from current records.
  List<LeakInsight> leakInsights() {
    final cafeSpend = payments
        .where((p) => p.categoryId == 'cat_cafe')
        .fold<int>(0, (s, p) => s + p.effectiveAmount);
    final subTotal = _subscriptions
        .where((s) => s.isActive)
        .fold<int>(0, (s, sub) => s + sub.amount);
    return [
      LeakInsight(
        id: 'leak_cafe',
        title: '오후 카페 지출 집중',
        description: '근무·학습 블록 직후 카페 지출이 반복되고 있습니다.',
        impactAmount: cafeSpend,
      ),
      LeakInsight(
        id: 'leak_sub',
        title: '고정 구독 점검',
        description: '활성 구독 ${_subscriptions.length}건의 월간 고정 지출입니다.',
        impactAmount: subTotal,
      ),
    ];
  }

  void addQuickNote(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    _quickNotes.add(
      QuickNote(
        id: 'note_${_clock().microsecondsSinceEpoch}',
        content: trimmed,
        createdAtUtc: _clock(),
      ),
    );
    notifyListeners();
  }

  void toggleTodo(String id) {
    final idx = _todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    _todos[idx] = _todos[idx].copyWith(isCompleted: !_todos[idx].isCompleted);
    notifyListeners();
  }

  void upsertCategory(Category category) {
    final idx = _categories.indexWhere((c) => c.id == category.id);
    if (idx == -1) {
      _categories.add(category);
    } else {
      _categories[idx] = category;
    }
    notifyListeners();
  }

  void updateLlmConfig(LlmConfig config) {
    _llmConfig = config;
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
