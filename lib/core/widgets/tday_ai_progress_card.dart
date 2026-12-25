import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../platform/llm_router.dart';

/// Displays smooth percentage progress while local/cloud AI drafts timelines or diaries.
class TdayAiProgressCard extends StatelessWidget {
  const TdayAiProgressCard({
    super.key,
    required this.progress,
    this.title = 'AI 작성 진행 중',
  });

  final AiProcessProgress progress;
  final String title;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final clamped = progress.percent.clamp(0, 100);
    final value = clamped / 100.0;

    return Semantics(
      label: '$title $clamped%, ${progress.stageLabel}',
      child: Container(
        padding: const EdgeInsets.all(TdaySpace.s16),
        decoration: BoxDecoration(
          color: cs.primaryContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(TdayRadius.lg),
          border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    title,
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '$clamped%',
                  style: tt.titleMedium?.tabular.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: value),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              builder: (context, animatedValue, _) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(TdayRadius.full),
                  child: LinearProgressIndicator(
                    value: animatedValue,
                    minHeight: 8,
                    backgroundColor: cs.surfaceContainerHighest,
                  ),
                );
              },
            ),
            const SizedBox(height: TdaySpace.s8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    progress.stageLabel,
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                if (progress.detail != null && progress.detail!.isNotEmpty)
                  Text(
                    progress.detail!,
                    style: tt.labelSmall?.tabular.copyWith(
                      color: cs.onSurfaceVariant,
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
