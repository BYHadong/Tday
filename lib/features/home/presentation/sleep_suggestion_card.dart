import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../timeline/presentation/block_editor_modal.dart';

/// Non-intrusive confirmation card shown for unconfirmed 3-tier sleep candidates.
class SleepSuggestionCard extends ConsumerWidget {
  const SleepSuggestionCard({
    super.key,
    required this.selectedDayStart,
    this.clock = defaultClock,
  });

  final DateTime selectedDayStart;
  final Clock clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(tdayStoreProvider);
    final candidates = store.sleepCandidatesForDate(selectedDayStart);
    if (candidates.isEmpty) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < candidates.length; i++) ...[
          if (i > 0) const SizedBox(height: TdaySpace.s8),
          _SingleSleepCandidateCard(
            candidate: candidates[i],
            cs: cs,
            tt: tt,
            tday: tday,
            onConfirm: () {
              final c = candidates[i];
              final created = store.confirmSleepCandidate(c);
              showTdaySnackBar(
                context,
                message:
                    '수면 기록(${formatDurationMinutes(c.durationMinutes)})을 추가했습니다.',
                action: SnackBarAction(
                  label: '되돌리기',
                  onPressed: () {
                    store.deleteActivity(created.id);
                    store.restoreDismissedSleepCandidate(c);
                  },
                ),
              );
            },
            onEditAndConfirm: () {
              final c = candidates[i];
              final draft = ActivityBlock(
                id: '',
                title: '수면',
                startUtc: c.startUtc,
                endUtc: c.endUtc,
                categoryId: 'cat_sleep',
                note: c.stagesSummary ?? '',
                sourceVersion: SourceVersion.userEdited,
                updatedAtUtc: clock(),
              );
              showTdayAuthoringModal<void>(
                context: context,
                builder: (_) => BlockEditorModal(
                  store: store,
                  clock: clock,
                  selectedDayStart: selectedDayStart,
                  existing: draft,
                  onSaved: () => store.removePendingSleepCandidate(c.id),
                ),
              );
            },
            onDismiss: () {
              final c = candidates[i];
              store.dismissSleepCandidate(c.id);
              showTdaySnackBar(
                context,
                message: '수면 제안을 숨겼습니다.',
                action: SnackBarAction(
                  label: '되돌리기',
                  onPressed: () => store.restoreDismissedSleepCandidate(c),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _SingleSleepCandidateCard extends StatelessWidget {
  const _SingleSleepCandidateCard({
    required this.candidate,
    required this.cs,
    required this.tt,
    required this.tday,
    required this.onConfirm,
    required this.onEditAndConfirm,
    required this.onDismiss,
  });

  final SleepCandidate candidate;
  final ColorScheme cs;
  final TextTheme tt;
  final TdayColors tday;
  final VoidCallback onConfirm;
  final VoidCallback onEditAndConfirm;
  final VoidCallback onDismiss;

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final sLocal = candidate.startUtc.toLocal();
    final eLocal = candidate.endUtc.toLocal();
    final rangeLabel = candidate.crossesLocalMidnight
        ? '${_hhmm(sLocal)} ~ 익일 ${_hhmm(eLocal)}'
        : '${_hhmm(sLocal)} ~ ${_hhmm(eLocal)}';
    final durationLabel = formatDurationMinutes(candidate.durationMinutes);

    final (chipBg, chipFg) = switch (candidate.source) {
      SleepSource.healthConnect => (tday.mint, tday.onPastel),
      SleepSource.sleepApi => (tday.sky, tday.onPastel),
      SleepSource.heuristic => (tday.lavender, tday.onPastel),
    };

    return Card(
      key: ValueKey('sleep_suggestion_card_${candidate.id}'),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tday.lavender.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                  ),
                  child: Icon(
                    Icons.bedtime_outlined,
                    size: 18,
                    color: tday.onPastel,
                  ),
                ),
                const SizedBox(width: TdaySpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: TdaySpace.s8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '수면 감지됨',
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: TdaySpace.s8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: chipBg,
                              borderRadius: BorderRadius.circular(
                                TdayRadius.full,
                              ),
                            ),
                            child: Text(
                              candidate.source.label,
                              style: tt.labelSmall?.copyWith(
                                color: chipFg,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$rangeLabel ($durationLabel)',
                        style: tt.bodySmall?.tabular.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (candidate.stagesSummary != null &&
                          candidate.stagesSummary!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          candidate.stagesSummary!,
                          style: tt.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s4,
              children: [
                TextButton(
                  key: ValueKey('sleep_dismiss_${candidate.id}'),
                  onPressed: onDismiss,
                  child: const Text('무시'),
                ),
                OutlinedButton(
                  key: ValueKey('sleep_edit_add_${candidate.id}'),
                  onPressed: onEditAndConfirm,
                  child: const Text('수정 후 추가'),
                ),
                FilledButton(
                  key: ValueKey('sleep_confirm_${candidate.id}'),
                  onPressed: onConfirm,
                  child: const Text('수면 기록으로 추가'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
