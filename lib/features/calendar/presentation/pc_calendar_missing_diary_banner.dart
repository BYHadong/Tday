import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/services/missing_diary_controller.dart';
import '../../../core/services/missing_diary_scanner.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../home/presentation/diary_sheet.dart';

/// PC-only Calendar banner showing whether the selected past/today date has a
/// diary yet, with a checkbox to include it in the shared batch authoring set.
///
/// Uses no `Icons.add` icon so existing Calendar `+` button selectors remain
/// unaffected.
class PcCalendarMissingDiaryBanner extends ConsumerWidget {
  const PcCalendarMissingDiaryBanner({
    super.key,
    required this.selectedDate,
    required this.todayLocal,
  });

  final DateTime selectedDate;
  final DateTime todayLocal;

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final normalizedSelected = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );
    final normalizedToday = DateTime(
      todayLocal.year,
      todayLocal.month,
      todayLocal.day,
    );
    if (normalizedSelected.isAfter(normalizedToday)) {
      return const SizedBox.shrink();
    }

    final store = ref.watch(tdayStoreProvider);
    final batchState = ref.watch(missingDiaryControllerProvider);
    final notifier = ref.read(missingDiaryControllerProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    final selectedKey = formatDateKey(normalizedSelected);
    final existingDiary = store.diaryForDate(selectedKey);
    final hasWrittenDiary =
        existingDiary != null && existingDiary.text.trim().isNotEmpty;

    final scanned = MissingDiaryScanner.scanMissingDays(
      store: store,
      todayLocal: normalizedToday,
      includeEmptyRecentDays: batchState.includeEmptyRecentDays,
      extraIncludedDateKeys: batchState.manuallyCheckedDateKeys,
    );
    final checkedKeys = notifier.resolveCheckedKeys(
      store: store,
      scanned: scanned,
    );

    void openBatchModal() {
      showPcMissingDiaryBatchModal(
        context,
        todayOverride: normalizedToday,
        onInspectDate: (date) => showTdayAuthoringModal<void>(
          context: context,
          builder: (_) => DiaryDetailSheet(initialDate: date),
        ),
      );
    }

    void openSelectedDiary() {
      showTdayAuthoringModal<void>(
        context: context,
        builder: (_) => DiaryDetailSheet(initialDate: normalizedSelected),
      );
    }

    if (hasWrittenDiary) {
      return Card(
        key: const ValueKey('pc_calendar_written_diary_banner'),
        color: tday.mint.withValues(alpha: 0.25),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.lg),
          side: BorderSide(color: tday.success.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s12,
            vertical: TdaySpace.s8,
          ),
          child: Row(
            children: [
              Icon(Icons.auto_stories_rounded, size: 18, color: tday.success),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${normalizedSelected.month}월 ${normalizedSelected.day}일 일기 작성 완료',
                      style: tt.labelLarge?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      existingDiary.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: openSelectedDiary,
                child: const Text('일기 보기'),
              ),
              if (checkedKeys.isNotEmpty) ...[
                const SizedBox(width: TdaySpace.s4),
                FilledButton.tonalIcon(
                  onPressed: openBatchModal,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                  label: Text('미작성 ${checkedKeys.length}일 한 번에 작성'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final dayInfo = MissingDiaryScanner.inspectDate(
      store: store,
      localDate: normalizedSelected,
    );
    final isChecked = checkedKeys.contains(selectedKey);
    final weekdayKo = _weekdays[normalizedSelected.weekday - 1];
    final progress = batchState.progress;

    return Card(
      key: const ValueKey('pc_calendar_missing_diary_banner'),
      color: cs.tertiaryContainer.withValues(alpha: 0.72),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        side: BorderSide(color: cs.tertiary.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s12,
          vertical: TdaySpace.s8,
        ),
        child: Wrap(
          spacing: TdaySpace.s8,
          runSpacing: TdaySpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  key: const ValueKey('pc_calendar_missing_diary_checkbox'),
                  value: isChecked,
                  onChanged: batchState.isGenerating
                      ? null
                      : (_) {
                          if (dayInfo.hasLogs ||
                              batchState.manuallyCheckedDateKeys.contains(
                                selectedKey,
                              )) {
                            notifier.toggleDate(
                              selectedKey,
                              hasAutoLogs: dayInfo.hasLogs,
                            );
                          } else {
                            notifier.addAndCheckDate(normalizedSelected);
                          }
                        },
                ),
                const SizedBox(width: TdaySpace.s4),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${normalizedSelected.month}월 ${normalizedSelected.day}일 ($weekdayKo) 일기가 아직 작성되지 않았습니다',
                        style: tt.labelLarge?.tabular.copyWith(
                          color: cs.onTertiaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        batchState.isGenerating && progress != null
                            ? '${progress.currentIndex}/${progress.totalCount}일 작성 중 '
                                  '(${progress.currentDateKey}) · ${progress.stageLabel}'
                            : dayInfo.toSourceSummaryLabel(),
                        style: tt.bodySmall?.tabular.copyWith(
                          color: cs.onTertiaryContainer.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: batchState.isGenerating ? null : openSelectedDiary,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s12,
                      vertical: TdaySpace.s4,
                    ),
                  ),
                  icon: const Icon(Icons.edit_note_rounded, size: 16),
                  label: const Text('이 날 작성'),
                ),
                FilledButton.icon(
                  key: const ValueKey('pc_calendar_batch_diary_button'),
                  onPressed: batchState.isGenerating ? null : openBatchModal,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s12,
                      vertical: TdaySpace.s4,
                    ),
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                  label: Text(
                    checkedKeys.isNotEmpty
                        ? '한 번에 작성 (${checkedKeys.length}일)'
                        : '미작성 목록 (${scanned.length}일)',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
