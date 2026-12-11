import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;

/// Circular progress ring for budget or active-time summary.
class SummaryProgressRing extends StatelessWidget {
  const SummaryProgressRing({
    super.key,
    required this.title,
    required this.valueText,
    required this.subtitleText,
    required this.progress,
    required this.ringColor,
    this.onTap,
  });

  final String title;
  final String valueText;
  final String subtitleText;
  final double progress;
  final Color ringColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: tt.titleSmall),
              const SizedBox(height: TdaySpace.s12),
              SizedBox(
                width: 88,
                height: 88,
                child: CustomPaint(
                  painter: _RingPainter(
                    progress: progress.clamp(0.0, 1.0),
                    activeColor: ringColor,
                    trackColor: cs.surfaceContainerHighest,
                  ),
                  child: Center(
                    child: Text(
                      '${(progress.clamp(0.0, 1.0) * 100).round()}%',
                      style: tt.titleMedium?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              Text(
                valueText,
                style: TdayTypography.numberMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: TdaySpace.s4),
              Text(
                subtitleText,
                style: tt.bodySmall?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 8.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}

/// AI daily briefing banner summarizing today's schedule and spending.
class AiBriefingBanner extends StatelessWidget {
  const AiBriefingBanner({
    super.key,
    required this.summary,
    this.onTap,
  });

  final String summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.secondaryContainer,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Row(
            children: [
              Icon(Icons.auto_awesome, color: cs.onSecondaryContainer),
              const SizedBox(width: TdaySpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI 오늘 브리핑',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: cs.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s4),
                    Text(
                      summary,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal 24-hour activity bar for desktop home view.
class HorizontalDayTimelineBar extends StatelessWidget {
  const HorizontalDayTimelineBar({
    super.key,
    required this.blocks,
    required this.categoriesById,
    required this.dayStartLocal,
  });

  final List<ActivityBlock> blocks;
  final Map<String, Category> categoriesById;
  final DateTime dayStartLocal;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tday = context.tdayColors;
    const totalMinutes = 24 * 60;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(TdayRadius.sm),
          child: Container(
            height: 20,
            color: cs.surfaceContainerHighest,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Stack(
                  children: [
                    for (final block in blocks)
                      _buildSegment(block, width, totalMinutes, tday, cs),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: TdaySpace.s4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final hour in const ['00:00', '06:00', '12:00', '18:00', '24:00'])
              Text(
                hour,
                style: Theme.of(context).textTheme.labelSmall?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSegment(
    ActivityBlock block,
    double totalWidth,
    int totalMinutes,
    TdayColors tday,
    ColorScheme cs,
  ) {
    final dayEnd = dayStartLocal.add(const Duration(days: 1));
    final start = block.startUtc.toLocal().isBefore(dayStartLocal)
        ? dayStartLocal
        : block.startUtc.toLocal();
    final end = block.endUtc.toLocal().isAfter(dayEnd)
        ? dayEnd
        : block.endUtc.toLocal();
    final startMin = start.difference(dayStartLocal).inMinutes;
    final durMin = end.difference(start).inMinutes;
    if (durMin <= 0) return const SizedBox.shrink();

    final left = (startMin / totalMinutes) * totalWidth;
    final segWidth = math.max(4.0, (durMin / totalMinutes) * totalWidth);
    final category = categoriesById[block.categoryId];
    final color = _toneColor(tday, category?.tone ?? TdayTone.sky, cs);

    return Positioned(
      left: left,
      top: 0,
      bottom: 0,
      width: segWidth,
      child: Tooltip(
        message: block.title,
        child: Container(color: color),
      ),
    );
  }

  Color _toneColor(TdayColors c, TdayTone tone, ColorScheme cs) =>
      switch (tone) {
        TdayTone.sky => c.sky,
        TdayTone.mint => c.mint,
        TdayTone.lavender => c.lavender,
        TdayTone.peach => c.peach,
        TdayTone.pink => c.pink,
        TdayTone.lemon => c.lemon,
        TdayTone.coral => c.coral,
      };
}

/// Weekly spending bar chart for desktop home view.
class WeeklySpendingTrendCard extends StatelessWidget {
  const WeeklySpendingTrendCard({
    super.key,
    required this.dailyTotals,
    required this.labels,
  });

  final List<int> dailyTotals;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final maxVal = dailyTotals.fold<int>(1, (a, b) => a > b ? a : b);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('주간 소비 트렌드', style: tt.titleMedium),
            const SizedBox(height: TdaySpace.s12),
            SizedBox(
              height: 110,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < dailyTotals.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s4,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Flexible(
                              child: FractionallySizedBox(
                                heightFactor: (dailyTotals[i] / maxVal).clamp(
                                  0.08,
                                  1.0,
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: cs.primary,
                                    borderRadius: BorderRadius.circular(
                                      TdayRadius.xs,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: TdaySpace.s4),
                            Text(
                              i < labels.length ? labels[i] : '',
                              style: tt.labelSmall?.tabular.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Upcoming subscriptions D-day reminder card for desktop home view.
class UpcomingSubscriptionsCard extends StatelessWidget {
  const UpcomingSubscriptionsCard({
    super.key,
    required this.subscriptions,
    required this.now,
    this.onTap,
  });

  final List<Subscription> subscriptions;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('다가오는 구독 결제', style: tt.titleMedium),
              const SizedBox(height: TdaySpace.s8),
              if (subscriptions.isEmpty)
                Text(
                  '예정된 구독 결제가 없습니다.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                )
              else
                for (final sub in subscriptions.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: TdaySpace.s4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(sub.name, style: tt.bodyMedium),
                        ),
                        Text(
                          'D-${_daysUntil(sub.nextBillingDateUtc)} · ${formatKrw(sub.amount)}',
                          style: tt.labelMedium?.tabular.copyWith(
                            color: cs.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  int _daysUntil(DateTime targetUtc) {
    final diff = targetUtc.toLocal().difference(now.toLocal()).inDays;
    return diff < 0 ? 0 : diff;
  }
}
