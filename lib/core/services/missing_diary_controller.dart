import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/data.dart';
import '../utils/time_split.dart';
import 'diary_generator.dart';
import 'missing_diary_scanner.dart';

/// Shared PC-only UI state for missing-diary selection and batch generation.
class MissingDiaryUiState {
  const MissingDiaryUiState({
    this.manuallyCheckedDateKeys = const {},
    this.manuallyUncheckedDateKeys = const {},
    this.includeEmptyRecentDays = false,
    this.hasBackfilledPcHistory = false,
    this.isGenerating = false,
    this.progress,
    this.lastResult,
    this.lastError,
  });

  final Set<String> manuallyCheckedDateKeys;
  final Set<String> manuallyUncheckedDateKeys;
  final bool includeEmptyRecentDays;
  final bool hasBackfilledPcHistory;
  final bool isGenerating;
  final BatchDiaryProgress? progress;
  final BatchDiaryGenerationResult? lastResult;
  final String? lastError;

  MissingDiaryUiState copyWith({
    Set<String>? manuallyCheckedDateKeys,
    Set<String>? manuallyUncheckedDateKeys,
    bool? includeEmptyRecentDays,
    bool? hasBackfilledPcHistory,
    bool? isGenerating,
    BatchDiaryProgress? progress,
    bool clearProgress = false,
    BatchDiaryGenerationResult? lastResult,
    bool clearLastResult = false,
    String? lastError,
    bool clearLastError = false,
  }) {
    return MissingDiaryUiState(
      manuallyCheckedDateKeys:
          manuallyCheckedDateKeys ?? this.manuallyCheckedDateKeys,
      manuallyUncheckedDateKeys:
          manuallyUncheckedDateKeys ?? this.manuallyUncheckedDateKeys,
      includeEmptyRecentDays:
          includeEmptyRecentDays ?? this.includeEmptyRecentDays,
      hasBackfilledPcHistory:
          hasBackfilledPcHistory ?? this.hasBackfilledPcHistory,
      isGenerating: isGenerating ?? this.isGenerating,
      progress: clearProgress ? null : (progress ?? this.progress),
      lastResult: clearLastResult ? null : (lastResult ?? this.lastResult),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Manages missing-diary checks and sequential batch AI diary authoring on PC.
class MissingDiaryController extends Notifier<MissingDiaryUiState> {
  bool _cancelRequested = false;

  @override
  MissingDiaryUiState build() => const MissingDiaryUiState();

  /// Resolves the active checked date keys for [scanned], excluding written days.
  Set<String> resolveCheckedKeys({
    required TdayStore store,
    required List<MissingDiaryDayInfo> scanned,
  }) {
    final checked = <String>{};
    for (final info in scanned) {
      if (MissingDiaryScanner.hasWrittenDiary(store, info.dateKey)) continue;
      final isAutoChecked =
          info.hasLogs &&
          !state.manuallyUncheckedDateKeys.contains(info.dateKey);
      final isManuallyChecked = state.manuallyCheckedDateKeys.contains(
        info.dateKey,
      );
      if (isAutoChecked || isManuallyChecked) {
        checked.add(info.dateKey);
      }
    }
    return checked;
  }

  /// Queries the last 30 days of Windows EventLog / browser history once per session.
  Future<void> ensurePcHistoryBackfilled({DateTime? todayOverride}) async {
    if (!isPcDesktopPlatform() || state.hasBackfilledPcHistory) return;
    state = state.copyWith(hasBackfilledPcHistory: true);
    final now = (todayOverride ?? DateTime.now()).toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final store = ref.read(tdayStoreProvider);
    try {
      await ref
          .read(diaryGeneratorProvider)
          .refreshPcTelemetryRange(
            store: store,
            startLocal: DateTime(today.year, today.month, today.day - 30),
            endLocal: today.add(const Duration(days: 1)),
          );
    } catch (_) {
      // Telemetry backfill is best-effort and must not disrupt the UI.
    }
  }

  /// Toggles whether [dateKey] is included in the next batch generation run.
  void toggleDate(String dateKey, {required bool hasAutoLogs}) {
    final checked = Set<String>.from(state.manuallyCheckedDateKeys);
    final unchecked = Set<String>.from(state.manuallyUncheckedDateKeys);
    if (hasAutoLogs) {
      if (unchecked.contains(dateKey)) {
        unchecked.remove(dateKey);
      } else {
        unchecked.add(dateKey);
        checked.remove(dateKey);
      }
    } else {
      if (checked.contains(dateKey)) {
        checked.remove(dateKey);
      } else {
        checked.add(dateKey);
        unchecked.remove(dateKey);
      }
    }
    state = state.copyWith(
      manuallyCheckedDateKeys: checked,
      manuallyUncheckedDateKeys: unchecked,
    );
  }

  /// Adds [date] to the checklist and marks it checked even if it has zero logs.
  void addAndCheckDate(DateTime date) {
    final key = formatDateKey(DateTime(date.year, date.month, date.day));
    final checked = Set<String>.from(state.manuallyCheckedDateKeys)..add(key);
    final unchecked = Set<String>.from(state.manuallyUncheckedDateKeys)
      ..remove(key);
    state = state.copyWith(
      manuallyCheckedDateKeys: checked,
      manuallyUncheckedDateKeys: unchecked,
    );
  }

  /// Checks every date key in [keys].
  void selectAll(Iterable<String> keys) {
    final keySet = keys.toSet();
    final checked = Set<String>.from(state.manuallyCheckedDateKeys)
      ..addAll(keySet);
    final unchecked = Set<String>.from(state.manuallyUncheckedDateKeys)
      ..removeAll(keySet);
    state = state.copyWith(
      manuallyCheckedDateKeys: checked,
      manuallyUncheckedDateKeys: unchecked,
    );
  }

  /// Unchecks every date key in [keys].
  void unselectAll(Iterable<String> keys) {
    final keySet = keys.toSet();
    final checked = Set<String>.from(state.manuallyCheckedDateKeys)
      ..removeAll(keySet);
    final unchecked = Set<String>.from(state.manuallyUncheckedDateKeys)
      ..addAll(keySet);
    state = state.copyWith(
      manuallyCheckedDateKeys: checked,
      manuallyUncheckedDateKeys: unchecked,
    );
  }

  /// Toggles visibility of recent empty days with zero stored logs.
  void setIncludeEmptyRecentDays(bool value) {
    state = state.copyWith(includeEmptyRecentDays: value);
  }

  /// Requests graceful cancellation after the current date finishes.
  void cancelGeneration() {
    _cancelRequested = true;
  }

  /// Sequentially generates AI diaries for checked dates (or [explicitDates]).
  Future<BatchDiaryGenerationResult?> generateCheckedDates({
    required DateTime todayLocal,
    List<DateTime>? explicitDates,
  }) async {
    if (state.isGenerating) return null;
    final store = ref.read(tdayStoreProvider);
    final targetDates = <DateTime>[];
    if (explicitDates != null) {
      targetDates.addAll(explicitDates);
    } else {
      final scanned = MissingDiaryScanner.scanMissingDays(
        store: store,
        todayLocal: todayLocal,
        includeEmptyRecentDays: state.includeEmptyRecentDays,
        extraIncludedDateKeys: state.manuallyCheckedDateKeys,
      );
      final checkedKeys = resolveCheckedKeys(store: store, scanned: scanned);
      for (final info in scanned) {
        if (checkedKeys.contains(info.dateKey)) {
          targetDates.add(info.dateLocal);
        }
      }
    }
    if (targetDates.isEmpty) return null;

    _cancelRequested = false;
    state = state.copyWith(
      isGenerating: true,
      clearLastError: true,
      clearLastResult: true,
      progress: BatchDiaryProgress(
        totalCount: targetDates.length,
        completedCount: 0,
        currentIndex: 1,
        currentDateKey: formatDateKey(targetDates.first),
        stageLabel: '일괄 작성 준비 중...',
        overallPercent: 2,
      ),
    );
    try {
      final res = await ref
          .read(diaryGeneratorProvider)
          .generateBatchForDates(
            store: store,
            dates: targetDates,
            onProgress: (p) {
              state = state.copyWith(progress: p);
            },
            isCancelled: () => _cancelRequested,
          );
      final remainingChecked = Set<String>.from(state.manuallyCheckedDateKeys)
        ..removeAll(res.generatedDateKeys);
      state = state.copyWith(
        isGenerating: false,
        clearProgress: true,
        lastResult: res,
        manuallyCheckedDateKeys: remainingChecked,
      );
      return res;
    } catch (e) {
      state = state.copyWith(
        isGenerating: false,
        clearProgress: true,
        lastError: '일기 일괄 작성 중 오류가 발생했습니다.',
      );
      return null;
    }
  }
}

final missingDiaryControllerProvider =
    NotifierProvider<MissingDiaryController, MissingDiaryUiState>(
      MissingDiaryController.new,
    );
