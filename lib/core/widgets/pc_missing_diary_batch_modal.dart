import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../data/data.dart';
import '../platform/llm_router.dart';
import '../services/missing_diary_controller.dart';
import '../services/missing_diary_scanner.dart';
import 'tday_ai_progress_card.dart';
import 'tday_authoring_card.dart';
import 'tday_date_time_picker.dart';
import 'tday_snackbar.dart';

/// Opens the PC-only batch missing-diary authoring modal.
Future<void> showPcMissingDiaryBatchModal(
  BuildContext context, {
  DateTime? todayOverride,
  ValueChanged<DateTime>? onInspectDate,
}) {
  return showTdayAuthoringModal<void>(
    context: context,
    builder: (_) => PcMissingDiaryBatchModal(
      todayOverride: todayOverride,
      onInspectDate: onInspectDate,
    ),
  );
}

/// Modal allowing PC users to check/add unwritten dates and batch-write AI diaries.
class PcMissingDiaryBatchModal extends ConsumerStatefulWidget {
  const PcMissingDiaryBatchModal({
    super.key,
    this.todayOverride,
    this.onInspectDate,
  });

  final DateTime? todayOverride;
  final ValueChanged<DateTime>? onInspectDate;

  @override
  ConsumerState<PcMissingDiaryBatchModal> createState() =>
      _PcMissingDiaryBatchModalState();
}

class _PcMissingDiaryBatchModalState
    extends ConsumerState<PcMissingDiaryBatchModal> {
  DateTime get _todayLocal {
    final now = (widget.todayOverride ?? DateTime.now()).toLocal();
    return DateTime(now.year, now.month, now.day);
  }

  Future<void> _pickAndAddDate() async {
    final picked = await showTdayDatePicker(
      context: context,
      initialDate: _todayLocal,
      firstDate: DateTime(2020),
      lastDate: _todayLocal,
    );
    if (picked == null || !mounted) return;
    ref.read(missingDiaryControllerProvider.notifier).addAndCheckDate(picked);
  }

  Future<void> _runBatch(List<MissingDiaryDayInfo> scanned) async {
    final notifier = ref.read(missingDiaryControllerProvider.notifier);
    final res = await notifier.generateCheckedDates(todayLocal: _todayLocal);
    if (!mounted || res == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (res.wasCancelled) {
      showTdayMessengerSnackBar(
        messenger,
        message: '일괄 작성을 중단했습니다. (${res.generatedDateKeys.length}일 저장됨)',
      );
      return;
    }
    if (res.failedDateKeys.isNotEmpty) {
      showTdayMessengerSnackBar(
        messenger,
        message:
            '${res.generatedDateKeys.length}일 작성 완료 · ${res.failedDateKeys.length}일 실패',
      );
      return;
    }
    showTdayMessengerSnackBar(
      messenger,
      message: '미작성 일기 ${res.generatedDateKeys.length}일 작성을 완료했습니다.',
    );
    if (res.generatedDateKeys.isNotEmpty && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(tdayStoreProvider);
    final state = ref.watch(missingDiaryControllerProvider);
    final notifier = ref.read(missingDiaryControllerProvider.notifier);
    final scanned = MissingDiaryScanner.scanMissingDays(
      store: store,
      todayLocal: _todayLocal,
      includeEmptyRecentDays: state.includeEmptyRecentDays,
      extraIncludedDateKeys: state.manuallyCheckedDateKeys,
    );
    final checkedKeys = notifier.resolveCheckedKeys(
      store: store,
      scanned: scanned,
    );

    return TdayAuthoringShell(
      heroIcon: Icons.auto_stories_rounded,
      title: '미작성 일기 한 번에 작성',
      subtitle: '시스템 로그와 하루 기록을 읽어 선택한 날짜의 일기를 연속으로 작성합니다',
      cancelLabel: state.isGenerating ? '닫기' : '취소',
      onCancel: state.isGenerating ? null : () => Navigator.of(context).pop(),
      submitLabel: state.isGenerating
          ? '작성 중...'
          : '한 번에 작성하기 (${checkedKeys.length}일)',
      onSubmit: (state.isGenerating || checkedKeys.isEmpty)
          ? null
          : () => _runBatch(scanned),
      children: [
        _BatchToolbarSection(
          includeEmptyRecentDays: state.includeEmptyRecentDays,
          totalCount: scanned.length,
          checkedCount: checkedKeys.length,
          disabled: state.isGenerating,
          onSelectAll: () => notifier.selectAll(scanned.map((e) => e.dateKey)),
          onUnselectAll: () =>
              notifier.unselectAll(scanned.map((e) => e.dateKey)),
          onToggleEmptyDays: notifier.setIncludeEmptyRecentDays,
          onAddDate: _pickAndAddDate,
        ),
        if (state.isGenerating && state.progress != null)
          TdayAuthoringSectionCard(
            icon: Icons.auto_awesome_rounded,
            title: '일기 연속 작성 진행 중',
            trailing: OutlinedButton(
              onPressed: notifier.cancelGeneration,
              child: const Text('작성 중단'),
            ),
            child: TdayAiProgressCard(
              title: '선택한 미작성 일기 작성 중',
              progress: AiProcessProgress(
                percent: state.progress!.overallPercent,
                stageLabel:
                    '${state.progress!.currentIndex}/${state.progress!.totalCount}일차 '
                    '(${state.progress!.currentDateKey}) · ${state.progress!.stageLabel}',
              ),
            ),
          ),
        TdayAuthoringSectionCard(
          icon: Icons.checklist_rounded,
          title: '작성할 날짜 목록',
          badgeText: '${checkedKeys.length}/${scanned.length}일 선택',
          child: scanned.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: TdaySpace.s12),
                  child: Text(
                    '미작성 일기가 없습니다. "기록 없는 최근 14일도 표시"를 켜거나 날짜를 직접 추가해 보세요.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: scanned.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final info = scanned[index];
                      final isChecked = checkedKeys.contains(info.dateKey);
                      return _MissingDayRow(
                        info: info,
                        isChecked: isChecked,
                        disabled: state.isGenerating,
                        onToggle: () => notifier.toggleDate(
                          info.dateKey,
                          hasAutoLogs: info.hasLogs,
                        ),
                        onInspect: widget.onInspectDate == null
                            ? null
                            : () {
                                Navigator.of(context).pop();
                                widget.onInspectDate!(info.dateLocal);
                              },
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _BatchToolbarSection extends StatelessWidget {
  const _BatchToolbarSection({
    required this.includeEmptyRecentDays,
    required this.totalCount,
    required this.checkedCount,
    required this.disabled,
    required this.onSelectAll,
    required this.onUnselectAll,
    required this.onToggleEmptyDays,
    required this.onAddDate,
  });

  final bool includeEmptyRecentDays;
  final int totalCount;
  final int checkedCount;
  final bool disabled;
  final VoidCallback onSelectAll;
  final VoidCallback onUnselectAll;
  final ValueChanged<bool> onToggleEmptyDays;
  final VoidCallback onAddDate;

  @override
  Widget build(BuildContext context) {
    return TdayAuthoringSectionCard(
      icon: Icons.tune_rounded,
      title: '날짜 필터 및 직접 추가',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: (disabled || totalCount == 0) ? null : onSelectAll,
                child: const Text('전체 선택'),
              ),
              TextButton(
                onPressed: (disabled || checkedCount == 0)
                    ? null
                    : onUnselectAll,
                child: const Text('선택 해제'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('pc_missing_diary_add_date_button'),
                onPressed: disabled ? null : onAddDate,
                icon: const Icon(Icons.calendar_today_rounded, size: 16),
                label: const Text('날짜 직접 추가'),
              ),
              FilterChip(
                selected: includeEmptyRecentDays,
                label: const Text('기록 없는 최근 14일도 표시'),
                onSelected: disabled ? null : onToggleEmptyDays,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MissingDayRow extends StatelessWidget {
  const _MissingDayRow({
    required this.info,
    required this.isChecked,
    required this.disabled,
    required this.onToggle,
    this.onInspect,
  });

  final MissingDiaryDayInfo info;
  final bool isChecked;
  final bool disabled;
  final VoidCallback onToggle;
  final VoidCallback? onInspect;

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final weekday = _weekdays[info.dateLocal.weekday - 1];
    final dateLabel =
        '${info.dateLocal.year}년 ${info.dateLocal.month}월 ${info.dateLocal.day}일 ($weekday)';

    return InkWell(
      onTap: disabled ? null : onToggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s4,
          vertical: TdaySpace.s8,
        ),
        child: Row(
          children: [
            Checkbox(
              value: isChecked,
              onChanged: disabled ? null : (_) => onToggle(),
            ),
            const SizedBox(width: TdaySpace.s4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateLabel,
                    style: tt.bodyMedium?.tabular.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    info.toSourceSummaryLabel(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodySmall?.tabular.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (onInspect != null)
              IconButton(
                tooltip: '이 날 일기 창 열기',
                onPressed: disabled ? null : onInspect,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
              ),
          ],
        ),
      ),
    );
  }
}
