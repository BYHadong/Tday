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
    this.horizontal = false,
    this.ringSize = 88,
    this.onTap,
  });

  final String title;
  final String valueText;
  final String subtitleText;
  final double progress;
  final Color ringColor;
  final bool horizontal;
  final double ringSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final ring = SizedBox(
      width: ringSize,
      height: ringSize,
      child: CustomPaint(
        painter: _RingPainter(
          progress: progress.clamp(0.0, 1.0),
          activeColor: ringColor,
          trackColor: cs.surfaceContainerHighest,
        ),
        child: Center(
          child: Text(
            '${(progress.clamp(0.0, 1.0) * 100).round()}%',
            style: (ringSize < 70 ? tt.labelLarge : tt.titleMedium)?.tabular
                .copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        child: Padding(
          padding: EdgeInsets.all(horizontal ? 20 : TdaySpace.s12),
          child: horizontal
              ? Row(
                  children: [
                    ring,
                    const SizedBox(width: TdaySpace.s16),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: tt.labelLarge?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: TdaySpace.s4),
                          Text(
                            valueText,
                            style: TdayTypography.numberMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: TdaySpace.s4),
                          Text(
                            subtitleText,
                            style: tt.bodySmall?.tabular.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: tt.labelLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: TdaySpace.s8),
                    ring,
                    const SizedBox(height: TdaySpace.s8),
                    Text(
                      valueText,
                      style:
                          (ringSize < 70
                                  ? tt.titleMedium
                                  : TdayTypography.numberMedium)
                              ?.tabular
                              .copyWith(fontWeight: FontWeight.w700),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitleText,
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
    final strokeWidth = size.width < 70 ? 6.5 : 8.0;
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

/// Lavender `tertiaryContainer` AI briefing card for Desktop Row 1 (`16:67`).
class DesktopHomeAiBriefingCard extends StatelessWidget {
  const DesktopHomeAiBriefingCard({
    super.key,
    required this.summary,
    this.onOpenStats,
    this.onOpenDiary,
  });

  final String summary;
  final VoidCallback? onOpenStats;
  final VoidCallback? onOpenDiary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Card(
      color: cs.tertiaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        side: BorderSide(color: cs.tertiary.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(TdayRadius.xs),
                    border: Border.all(
                      color: cs.tertiary.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_awesome, size: 12, color: cs.tertiary),
                      const SizedBox(width: 4),
                      Text(
                        'AI 초안',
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
                    '오늘의 로컬 AI 브리핑',
                    style: tt.titleSmall?.copyWith(
                      color: cs.onTertiaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onOpenDiary != null)
                  TextButton.icon(
                    onPressed: onOpenDiary,
                    icon: const Icon(Icons.edit_note_rounded, size: 16),
                    label: const Text('오늘 일기'),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            Text(
              summary,
              style: tt.bodyMedium?.copyWith(color: cs.onTertiaryContainer),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (onOpenStats != null) ...[
              const SizedBox(height: TdaySpace.s4),
              InkWell(
                onTap: onOpenStats,
                borderRadius: BorderRadius.circular(TdayRadius.xs),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '통계에서 자세히 보기 →',
                    style: tt.labelMedium?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// AI daily briefing banner summarizing today's schedule and spending.
class AiBriefingBanner extends StatelessWidget {
  const AiBriefingBanner({super.key, required this.summary, this.onTap});

  final String summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Card(
      color: cs.tertiaryContainer,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(TdayRadius.xs),
                  border: Border.all(color: cs.tertiary.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome, size: 12, color: cs.tertiary),
                    const SizedBox(width: 4),
                    Text(
                      'AI 초안',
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
                  summary,
                  style: tt.bodySmall?.copyWith(color: cs.onTertiaryContainer),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal 24-hour activity bar & 4-period `timeline-2` spine for desktop home view.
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
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    const totalMinutes = 24 * 60;
    const periods = [
      (label: '오전', range: '07:00–12:00'),
      (label: '오후', range: '12:00–17:00'),
      (label: '저녁', range: '17:00–21:00'),
      (label: '야간', range: '21:00–24:00'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final p in periods)
              Expanded(
                child: Row(
                  children: [
                    Text(
                      p.label,
                      style: tt.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        p.range,
                        style: tt.labelSmall?.tabular.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: TdaySpace.s8),
        ClipRRect(
          borderRadius: BorderRadius.circular(TdayRadius.full),
          child: Container(
            height: 12,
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
            for (final hour in const [
              '00:00',
              '06:00',
              '12:00',
              '18:00',
              '24:00',
            ])
              Text(
                hour,
                style: tt.labelSmall?.tabular.copyWith(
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

/// Weekly spending bar chart for desktop home view (`16:147`).
class WeeklySpendingTrendCard extends StatelessWidget {
  const WeeklySpendingTrendCard({
    super.key,
    required this.dailyTotals,
    required this.labels,
    this.onOpenStats,
    this.expandHeight = false,
  });

  final List<int> dailyTotals;
  final List<String> labels;
  final VoidCallback? onOpenStats;
  final bool expandHeight;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final maxVal = dailyTotals.fold<int>(1, (a, b) => a > b ? a : b);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '주간 소비 트렌드',
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onOpenStats != null)
                  TextButton.icon(
                    onPressed: onOpenStats,
                    icon: const Icon(Icons.insights_outlined, size: 16),
                    label: const Text('통계 열기'),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            if (expandHeight)
              Expanded(child: _buildChartRow(cs, tt, tday, maxVal))
            else
              SizedBox(
                height: 120,
                child: _buildChartRow(cs, tt, tday, maxVal),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildChartRow(
    ColorScheme cs,
    TextTheme tt,
    TdayColors tday,
    int maxVal,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < dailyTotals.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: FractionallySizedBox(
                      heightFactor: (dailyTotals[i] / maxVal).clamp(0.1, 1.0),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 40),
                        decoration: BoxDecoration(
                          color: i == dailyTotals.length - 1
                              ? cs.primary
                              : tday.chartSky,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(TdayRadius.sm),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: TdaySpace.s8),
                  Text(
                    i < labels.length ? labels[i] : '',
                    style: tt.labelSmall?.tabular.copyWith(
                      color: i == dailyTotals.length - 1
                          ? cs.primary
                          : cs.onSurfaceVariant,
                      fontWeight: i == dailyTotals.length - 1
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Upcoming subscriptions D-day reminder card for home view (`16:175`).
class UpcomingSubscriptionsCard extends StatelessWidget {
  const UpcomingSubscriptionsCard({
    super.key,
    required this.subscriptions,
    required this.now,
    this.onTap,
    this.expandHeight = false,
  });

  final List<Subscription> subscriptions;
  final DateTime now;
  final VoidCallback? onTap;
  final bool expandHeight;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final tday = context.tdayColors;
    final nowLocal = now.toLocal();
    final activeSubs = subscriptions.where((s) => s.isActive).toList()
      ..sort((a, b) {
        final cmp = a
            .upcomingBillingDateLocal(nowLocal)
            .compareTo(b.upcomingBillingDateLocal(nowLocal));
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });
    final monthlyEq = activeSubs.fold<int>(
      0,
      (sum, s) => sum + s.monthlyEquivalentAmount,
    );

    Widget buildList({required bool shrinkWrap}) {
      return Scrollbar(
        child: ListView.separated(
          shrinkWrap: shrinkWrap,
          itemCount: activeSubs.length,
          separatorBuilder: (_, _) => const SizedBox(height: TdaySpace.s4),
          itemBuilder: (context, i) {
            final sub = activeSubs[i];
            final nextDate = sub.upcomingBillingDateLocal(nowLocal);
            final daysUntil = sub.daysUntilNextBilling(nowLocal);
            return _SubscriptionPreviewRow(
              sub: sub,
              nextBillingLocal: nextDate,
              daysUntil: daysUntil,
              avatarBg: switch (i % 3) {
                0 => tday.lavender,
                1 => tday.sky,
                _ => tday.mint,
              },
            );
          },
        ),
      );
    }

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            '다가오는 구독 결제',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: TdaySpace.s8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer,
                            borderRadius: BorderRadius.circular(
                              TdayRadius.full,
                            ),
                          ),
                          child: Text(
                            '${activeSubs.length}건',
                            style: tt.labelSmall?.tabular.copyWith(
                              color: cs.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Flexible(
                    flex: 0,
                    child: Text(
                      '월 환산 ${formatKrw(monthlyEq)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelMedium?.tabular.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s12),
              if (activeSubs.isEmpty)
                Text(
                  '예정된 구독 결제가 없습니다.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                )
              else if (expandHeight)
                Expanded(child: buildList(shrinkWrap: false))
              else if (activeSubs.length <= 5)
                buildList(shrinkWrap: true)
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: buildList(shrinkWrap: false),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubscriptionPreviewRow extends StatelessWidget {
  const _SubscriptionPreviewRow({
    required this.sub,
    required this.nextBillingLocal,
    required this.daysUntil,
    required this.avatarBg,
  });

  final Subscription sub;
  final DateTime nextBillingLocal;
  final int daysUntil;
  final Color avatarBg;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final isUrgent = daysUntil <= 3;
    final dDayLabel = daysUntil == 0 ? '오늘 결제' : 'D-$daysUntil';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: avatarBg, shape: BoxShape.circle),
            child: Icon(
              sub.isYearly
                  ? Icons.event_repeat_rounded
                  : Icons.subscriptions_outlined,
              size: 17,
              color: tday.onPastel,
            ),
          ),
          const SizedBox(width: TdaySpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        sub.name,
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (sub.isYearly) ...[
                      const SizedBox(width: TdaySpace.s4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: cs.tertiaryContainer,
                          borderRadius: BorderRadius.circular(TdayRadius.xs),
                        ),
                        child: Text(
                          '연간',
                          style: tt.labelSmall?.copyWith(
                            color: cs.onTertiaryContainer,
                            fontWeight: FontWeight.w700,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  '${nextBillingLocal.month}월 ${nextBillingLocal.day}일 결제 예정',
                  style: tt.labelSmall?.tabular.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: TdaySpace.s8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: isUrgent ? cs.errorContainer : cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(TdayRadius.xs),
            ),
            child: Text(
              dDayLabel,
              style: tt.labelSmall?.tabular.copyWith(
                color: isUrgent ? cs.onErrorContainer : cs.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: TdaySpace.s8),
          Text(
            '${formatKrw(sub.amount)}${sub.isYearly ? '/년' : ''}',
            style: tt.labelLarge?.tabular.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Compact 6-slot horizontal ruler (`timeline-3`) for Mobile Home card.
class CompactMobileTimeline3Ruler extends StatelessWidget {
  const CompactMobileTimeline3Ruler({super.key, required this.activeHour});

  final int activeHour;

  static const _slots = [
    (label: '07시', min: 0, max: 10),
    (label: '10시', min: 10, max: 12),
    (label: '12시', min: 12, max: 15),
    (label: '15시', min: 15, max: 18),
    (label: '18시', min: 18, max: 21),
    (label: '21시', min: 21, max: 24),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        for (final slot in _slots)
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: activeHour >= slot.min && activeHour < slot.max
                        ? cs.primary
                        : cs.outlineVariant,
                    width: activeHour >= slot.min && activeHour < slot.max
                        ? 3
                        : 1.5,
                  ),
                ),
              ),
              child: Text(
                slot.label,
                style: tt.labelSmall?.tabular.copyWith(
                  color: activeHour >= slot.min && activeHour < slot.max
                      ? cs.primary
                      : cs.onSurfaceVariant,
                  fontWeight: activeHour >= slot.min && activeHour < slot.max
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
