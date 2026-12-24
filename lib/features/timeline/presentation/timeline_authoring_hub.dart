import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../theme/tday_theme.dart';

/// Card-based quick authoring hub for Todo, Schedule, Routine, Expense, and Activity Block.
class TimelineQuickAuthoringHubCard extends StatefulWidget {
  const TimelineQuickAuthoringHubCard({
    super.key,
    required this.quickNotes,
    this.unlinkedCount = 0,
    required this.onAuthorTodo,
    required this.onAuthorSchedule,
    required this.onAuthorHabit,
    required this.onAuthorExpense,
    required this.onAuthorBlock,
    required this.onOpenQuickCapture,
    required this.onConvertQuickNote,
    this.onSubmitQuickNote,
    this.onTapUnlinkedBanner,
  });

  final List<QuickNote> quickNotes;
  final int unlinkedCount;
  final VoidCallback onAuthorTodo;
  final VoidCallback onAuthorSchedule;
  final VoidCallback onAuthorHabit;
  final VoidCallback onAuthorExpense;
  final VoidCallback onAuthorBlock;
  final VoidCallback onOpenQuickCapture;
  final ValueChanged<String> onConvertQuickNote;
  final ValueChanged<String>? onSubmitQuickNote;
  final VoidCallback? onTapUnlinkedBanner;

  @override
  State<TimelineQuickAuthoringHubCard> createState() =>
      _TimelineQuickAuthoringHubCardState();
}

class _TimelineQuickAuthoringHubCardState
    extends State<TimelineQuickAuthoringHubCard> {
  final _quickInput = TextEditingController();

  @override
  void dispose() {
    _quickInput.dispose();
    super.dispose();
  }

  void _submitInline() {
    final text = _quickInput.text.trim();
    if (text.isEmpty) {
      widget.onOpenQuickCapture();
      return;
    }
    widget.onSubmitQuickNote?.call(text);
    _quickInput.clear();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    final items = [
      (
        label: '할 일',
        icon: Icons.task_alt,
        bg: tday.sky,
        onTap: widget.onAuthorTodo,
      ),
      (
        label: '예정',
        icon: Icons.event_rounded,
        bg: tday.lavender,
        onTap: widget.onAuthorSchedule,
      ),
      (
        label: '루틴',
        icon: Icons.loop_rounded,
        bg: tday.mint,
        onTap: widget.onAuthorHabit,
      ),
      (
        label: '지출',
        icon: Icons.payments_outlined,
        bg: tday.peach,
        onTap: widget.onAuthorExpense,
      ),
      (
        label: '일과',
        icon: Icons.view_timeline_rounded,
        bg: tday.pink,
        onTap: widget.onAuthorBlock,
      ),
    ];

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
        side: BorderSide(
          color: tday.mintGlowBorder.withValues(alpha: 0.75),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s16,
              vertical: TdaySpace.s12,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  tday.sky.withValues(alpha: 0.55),
                  tday.lavender.withValues(alpha: 0.45),
                  tday.mint.withValues(alpha: 0.5),
                ],
              ),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(TdayRadius.xl),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    '✦ 무엇을 기록할까요?',
                    style: tt.titleSmall?.copyWith(
                      color: tday.authoringCardFg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '유형 탭 · AI 한 줄 입력',
                  style: tt.labelSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.unlinkedCount > 0) ...[
                  Material(
                    color: cs.primaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                    child: InkWell(
                      onTap: widget.onTapUnlinkedBanner,
                      borderRadius: BorderRadius.circular(TdayRadius.md),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s12,
                          vertical: TdaySpace.s8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.notifications_active_outlined,
                              size: 18,
                              color: cs.primary,
                            ),
                            const SizedBox(width: TdaySpace.s8),
                            Expanded(
                              child: Text(
                                '수집된 결제 알림 ${widget.unlinkedCount}건',
                                style: tt.labelLarge?.tabular.copyWith(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '연결하기 →',
                              style: tt.labelMedium?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: TdaySpace.s12),
                ],
                Row(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const SizedBox(width: TdaySpace.s8),
                      Expanded(
                        child: _HubActionTile(
                          label: items[i].label,
                          icon: items[i].icon,
                          badgeBg: items[i].bg,
                          badgeFg: tday.onPastel,
                          onTap: items[i].onTap,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: TdaySpace.s12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _quickInput,
                        onSubmitted: (_) => _submitInline(),
                        decoration: InputDecoration(
                          hintText: '한 줄 입력 (예: 점심 순두부 9,500원)...',
                          isDense: true,
                          filled: true,
                          fillColor: cs.surfaceContainerLow,
                          prefixIcon: Icon(
                            Icons.auto_awesome,
                            size: 18,
                            color: cs.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    FilledButton(
                      onPressed: _submitInline,
                      child: const Text('작성'),
                    ),
                  ],
                ),
                if (widget.quickNotes.isNotEmpty) ...[
                  const SizedBox(height: TdaySpace.s12),
                  Wrap(
                    spacing: TdaySpace.s8,
                    runSpacing: TdaySpace.s8,
                    children: [
                      for (final note in widget.quickNotes.take(4))
                        ActionChip(
                          avatar: const Icon(Icons.bolt, size: 16),
                          label: Text(note.content),
                          onPressed: () => widget.onConvertQuickNote(note.id),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HubActionTile extends StatelessWidget {
  const _HubActionTile({
    required this.label,
    required this.icon,
    required this.badgeBg,
    required this.badgeFg,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color badgeBg;
  final Color badgeFg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: '$label 작성',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s4,
            vertical: TdaySpace.s8,
          ),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(TdayRadius.md),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(TdayRadius.sm),
                ),
                child: Icon(icon, size: 16, color: badgeFg),
              ),
              const SizedBox(height: TdaySpace.s4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
