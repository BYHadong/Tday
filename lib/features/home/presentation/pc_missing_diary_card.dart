import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/services/diary_generator.dart';
import '../../../core/services/missing_diary_controller.dart';
import '../../../core/services/missing_diary_scanner.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'diary_sheet.dart';

/// PC-only Home card that replaces "오늘의 로컬 AI 브리핑" with missing-diary
/// detection, checkable date chips, and one-click batch AI diary generation.
///
/// Safe inside [IntrinsicHeight]: never uses `LayoutBuilder` or `ListView`.
class PcMissingDiaryHomeCard extends ConsumerStatefulWidget {
  const PcMissingDiaryHomeCard({
    super.key,
    required this.todayLocal,
    required this.selectedDate,
    this.compact = false,
    this.onOpenSelectedDiary,
  });

  final DateTime todayLocal;
  final DateTime selectedDate;
  final bool compact;
  final VoidCallback? onOpenSelectedDiary;

  @override
  ConsumerState<PcMissingDiaryHomeCard> createState() =>
      _PcMissingDiaryHomeCardState();
}

class _PcMissingDiaryHomeCardState
    extends ConsumerState<PcMissingDiaryHomeCard> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(missingDiaryControllerProvider.notifier)
          .ensurePcHistoryBackfilled(todayOverride: widget.todayLocal);
    });
  }

  void _openBatchModal() {
    showPcMissingDiaryBatchModal(
      context,
      todayOverride: widget.todayLocal,
      onInspectDate: (date) => showTdayAuthoringModal<void>(
        context: context,
        builder: (_) => DiaryDetailSheet(initialDate: date),
      ),
    );
  }

  Future<void> _runQuickBatch() async {
    final res = await ref
        .read(missingDiaryControllerProvider.notifier)
        .generateCheckedDates(todayLocal: widget.todayLocal);
    if (!mounted || res == null) return;
    final msg = ScaffoldMessenger.maybeOf(context);
    if (res.wasCancelled) {
      showTdayMessengerSnackBar(
        msg,
        message: '일괄 작성을 중단했습니다. (${res.generatedDateKeys.length}일 저장됨)',
      );
      return;
    }
    showTdayMessengerSnackBar(
      msg,
      message: res.failedDateKeys.isEmpty
          ? '미작성 일기 ${res.generatedDateKeys.length}일 작성을 완료했습니다.'
          : '${res.generatedDateKeys.length}일 작성 · ${res.failedDateKeys.length}일 실패',
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(tdayStoreProvider);
    final state = ref.watch(missingDiaryControllerProvider);
    final notifier = ref.read(missingDiaryControllerProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final scanned = MissingDiaryScanner.scanMissingDays(
      store: store,
      todayLocal: widget.todayLocal,
      includeEmptyRecentDays: state.includeEmptyRecentDays,
      extraIncludedDateKeys: state.manuallyCheckedDateKeys,
    );
    final checkedKeys = notifier.resolveCheckedKeys(
      store: store,
      scanned: scanned,
    );
    final hasMissing = scanned.isNotEmpty;
    final badgeText = hasMissing ? '${scanned.length}일 미작성' : '모두 완료';

    return Card(
      key: const ValueKey('pc_home_missing_diary_card'),
      color: cs.tertiaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        side: BorderSide(color: cs.tertiary.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: EdgeInsets.all(widget.compact ? TdaySpace.s12 : TdaySpace.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _CardHeaderRow(
              badgeText: badgeText,
              hasMissing: hasMissing,
              onOpenBatchModal: _openBatchModal,
              onOpenSelectedDiary: widget.onOpenSelectedDiary,
            ),
            const SizedBox(height: TdaySpace.s8),
            if (state.isGenerating && state.progress != null)
              _ProgressBody(
                progress: state.progress!,
                onCancel: notifier.cancelGeneration,
              )
            else if (hasMissing) ...[
              Text(
                MissingDiaryScanner.formatMissingHeadline(
                  scanned.map((e) => e.dateLocal).toList(),
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(
                  color: cs.onTertiaryContainer,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s4,
                runSpacing: TdaySpace.s4,
                children: [
                  for (final info in scanned.take(3))
                    _SelectableDatePill(
                      label: '${info.dateLocal.month}.${info.dateLocal.day}',
                      selected: checkedKeys.contains(info.dateKey),
                      onTap: () => notifier.toggleDate(
                        info.dateKey,
                        hasAutoLogs: info.hasLogs,
                      ),
                    ),
                  if (scanned.length > 3)
                    _MoreDatesPill(
                      extraCount: scanned.length - 3,
                      onTap: _openBatchModal,
                    ),
                ],
              ),
            ] else
              Text(
                '시스템 로그가 기록된 모든 날짜의 일기가 작성되었습니다. 지난 날짜를 직접 선택해 작성할 수도 있습니다.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(color: cs.onTertiaryContainer),
              ),
            if (!state.isGenerating) ...[
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (checkedKeys.isNotEmpty) ...[
                    FilledButton.icon(
                      key: const ValueKey('pc_home_batch_write_diaries_button'),
                      onPressed: _runQuickBatch,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s12,
                          vertical: TdaySpace.s4,
                        ),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                      label: Text('한 번에 작성하기 (${checkedKeys.length}일)'),
                    ),
                    TextButton(
                      onPressed: _openBatchModal,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s8,
                        ),
                      ),
                      child: const Text('날짜 선택'),
                    ),
                  ] else
                    OutlinedButton.icon(
                      onPressed: _openBatchModal,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s12,
                          vertical: TdaySpace.s4,
                        ),
                      ),
                      icon: const Icon(
                        Icons.playlist_add_check_rounded,
                        size: 16,
                      ),
                      label: const Text('미작성 날짜 선택 · 추가'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardHeaderRow extends StatelessWidget {
  const _CardHeaderRow({
    required this.badgeText,
    required this.hasMissing,
    required this.onOpenBatchModal,
    this.onOpenSelectedDiary,
  });

  final String badgeText;
  final bool hasMissing;
  final VoidCallback onOpenBatchModal;
  final VoidCallback? onOpenSelectedDiary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final pillColor = hasMissing ? tday.coral : tday.mint;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(TdayRadius.xs),
            border: Border.all(color: cs.tertiary.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded, size: 12, color: cs.tertiary),
              const SizedBox(width: 3),
              Text(
                'AI 일기',
                style: tt.labelSmall?.copyWith(
                  color: cs.onTertiaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: TdaySpace.s8),
        Expanded(
          child: Text(
            '미작성한 일기',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.titleSmall?.copyWith(
              color: cs.onTertiaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: pillColor.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(TdayRadius.full),
          ),
          child: Text(
            badgeText,
            style: tt.labelSmall?.tabular.copyWith(
              color: tday.onPastel,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (onOpenSelectedDiary != null)
          TextButton(
            onPressed: onOpenSelectedDiary,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s8),
            ),
            child: const Text('오늘 일기'),
          )
        else
          TextButton(
            onPressed: onOpenBatchModal,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s8),
            ),
            child: const Text('목록'),
          ),
      ],
    );
  }
}

class _ProgressBody extends StatelessWidget {
  const _ProgressBody({required this.progress, required this.onCancel});

  final BatchDiaryProgress progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(value: progress.overallPercent / 100),
        const SizedBox(height: TdaySpace.s4),
        Row(
          children: [
            Expanded(
              child: Text(
                '${progress.currentIndex}/${progress.totalCount}일 작성 중 '
                '(${progress.currentDateKey}) · ${progress.stageLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelSmall?.tabular.copyWith(
                  color: cs.onTertiaryContainer,
                ),
              ),
            ),
            TextButton(
              onPressed: onCancel,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s8),
              ),
              child: const Text('중단'),
            ),
          ],
        ),
      ],
    );
  }
}

class _SelectableDatePill extends StatelessWidget {
  const _SelectableDatePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? cs.primary : cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(TdayRadius.sm),
          border: Border.all(color: selected ? cs.primary : cs.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank,
              size: 13,
              color: selected ? cs.onPrimary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: tt.labelSmall?.tabular.copyWith(
                color: selected ? cs.onPrimary : cs.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreDatesPill extends StatelessWidget {
  const _MoreDatesPill({required this.extraCount, required this.onTap});

  final int extraCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(TdayRadius.sm),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Text(
          '+$extraCount일 더보기',
          style: tt.labelSmall?.tabular.copyWith(
            color: cs.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
