import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../domain/stats_calculator.dart';

/// SCR-007: 통계 & 3축 교차 분석 화면.
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key, this.clock = defaultClock});
  final Clock clock;

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  StatsPeriod _period = StatsPeriod.weekly;
  StatsAxis _axis = StatsAxis.cross;
  DateTimeRange? _customRange;

  Future<void> _selectPeriod(StatsPeriod period) async {
    if (period != StatsPeriod.custom) {
      setState(() => _period = period);
      return;
    }
    final now = widget.clock().toLocal();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange:
          _customRange ??
          DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customRange = picked;
      _period = StatsPeriod.custom;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        final nowLocal = widget.clock().toLocal();
        final stats = StatsCalculator.computeCategoryStats(
          activities: _store.activities,
          payments: _store.payments,
          categoriesById: _store.categoriesById,
          period: _period,
          axis: _axis,
          nowLocal: nowLocal,
          subscriptions: _store.subscriptions,
          customStart: _customRange?.start,
          customEnd: _customRange?.end.add(const Duration(days: 1)),
        );
        final heatmap = StatsCalculator.computeHeatmap(
          activities: _store.activities,
          payments: _store.payments,
          period: _period,
          axis: _axis,
          nowLocal: nowLocal,
          customStart: _customRange?.start,
          customEnd: _customRange?.end.add(const Duration(days: 1)),
        );
        final insights = _store.leakInsights();

        return Scaffold(
          appBar: AppBar(
            title: const Text('통계 & 3축 교차 분석'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: TdaySpace.s12),
                child: FilledButton.tonalIcon(
                  onPressed: () => context.push(TdayRoute.exportImport),
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: const Text('리포트 내보내기'),
                ),
              ),
            ],
          ),
          body: TdayStateView(
            mode: ref.watch(uiStateModeProvider),
            emptyTitle: '분석할 기록이 아직 없습니다',
            emptySubtitle: '활동이나 지출을 기록하면 3축 교차 분석이 시작됩니다.',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final isWide = width >= 1024;
                final isTablet = width >= 600 && width < 1024;

                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    TdaySpace.s16,
                    TdaySpace.s16,
                    TdaySpace.s16,
                    TdaySpace.listBottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (width < 600) ...[
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          style: SegmentedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: TdaySpace.s8,
                            ),
                          ),
                          segments: const [
                            ButtonSegment(
                              value: false,
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '가계부',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                            ButtonSegment(
                              value: true,
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('통계', maxLines: 1, softWrap: false),
                              ),
                            ),
                          ],
                          selected: const {true},
                          onSelectionChanged: (s) {
                            if (!s.first) context.go(TdayRoute.ledger);
                          },
                        ),
                        const SizedBox(height: TdaySpace.s12),
                      ],
                      _FilterBar(
                        period: _period,
                        axis: _axis,
                        isWide: isWide || isTablet,
                        onPeriodChanged: _selectPeriod,
                        onAxisChanged: (a) => setState(() => _axis = a),
                      ),
                      const SizedBox(height: TdaySpace.s16),
                      if (insights.isNotEmpty) ...[
                        _LeakInsightSection(insights: insights),
                        const SizedBox(height: TdaySpace.s16),
                      ],
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: _CategoryComparisonCard(
                                stats: stats,
                                axis: _axis,
                              ),
                            ),
                            const SizedBox(width: TdaySpace.s16),
                            Expanded(
                              flex: 2,
                              child: _DayHourHeatmapCard(cells: heatmap),
                            ),
                          ],
                        )
                      else ...[
                        _CategoryComparisonCard(stats: stats, axis: _axis),
                        const SizedBox(height: TdaySpace.s16),
                        _DayHourHeatmapCard(cells: heatmap),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.period,
    required this.axis,
    required this.isWide,
    required this.onPeriodChanged,
    required this.onAxisChanged,
  });

  final StatsPeriod period;
  final StatsAxis axis;
  final bool isWide;
  final ValueChanged<StatsPeriod> onPeriodChanged;
  final ValueChanged<StatsAxis> onAxisChanged;

  @override
  Widget build(BuildContext context) {
    final compactStyle = SegmentedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s8),
    );
    final periodBtn = SegmentedButton<StatsPeriod>(
      showSelectedIcon: false,
      style: compactStyle,
      segments: StatsPeriod.values
          .map(
            (p) => ButtonSegment(
              value: p,
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(p.label, maxLines: 1, softWrap: false),
              ),
            ),
          )
          .toList(),
      selected: {period},
      onSelectionChanged: (s) => onPeriodChanged(s.first),
    );
    final axisBtn = SegmentedButton<StatsAxis>(
      showSelectedIcon: false,
      style: compactStyle,
      segments: StatsAxis.values
          .map(
            (a) => ButtonSegment(
              value: a,
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(a.label, maxLines: 1, softWrap: false),
              ),
            ),
          )
          .toList(),
      selected: {axis},
      onSelectionChanged: (s) => onAxisChanged(s.first),
    );

    if (isWide) {
      return Wrap(
        spacing: TdaySpace.s12,
        runSpacing: TdaySpace.s8,
        alignment: WrapAlignment.spaceBetween,
        children: [periodBtn, axisBtn],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        periodBtn,
        const SizedBox(height: TdaySpace.s8),
        axisBtn,
      ],
    );
  }
}

class _LeakInsightSection extends StatelessWidget {
  const _LeakInsightSection({required this.insights});

  final List<LeakInsight> insights;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      color: cs.primaryContainer.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, color: cs.primary, size: 20),
                const SizedBox(width: TdaySpace.s8),
                Text('PC 로컬 LLM 3축 누수 탐지', style: text.titleSmall),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            for (final item in insights) ...[
              Text(item.title, style: text.titleMedium),
              const SizedBox(height: TdaySpace.s4),
              Text(
                item.description,
                style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (item != insights.last) const Divider(height: TdaySpace.s24),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryComparisonCard extends StatelessWidget {
  const _CategoryComparisonCard({required this.stats, required this.axis});

  final List<CategoryStat> stats;
  final StatsAxis axis;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final tday = Theme.of(context).extension<TdayColors>()!;
    final maxMin = stats.fold<int>(1, (m, s) => s.minutes > m ? s.minutes : m);
    final maxAmt = stats.fold<int>(
      1,
      (m, s) => s.amountKrw > m ? s.amountKrw : m,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('카테고리별 시간 vs 지출 비교', style: text.titleMedium),
            const SizedBox(height: TdaySpace.s12),
            if (stats.isEmpty)
              Text(
                '선택한 기간에 기록이 없습니다.',
                style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              )
            else
              for (final s in stats) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TdayCategoryChip(category: s.category),
                          const Spacer(),
                          if (axis != StatsAxis.expense)
                            Text(
                              formatDurationMinutes(s.minutes),
                              style: text.labelLarge?.tabular,
                            ),
                          if (axis == StatsAxis.cross)
                            const SizedBox(width: TdaySpace.s12),
                          if (axis != StatsAxis.time)
                            Text(
                              formatKrw(s.amountKrw),
                              style: text.labelLarge?.tabular.copyWith(
                                color: cs.primary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: TdaySpace.s8),
                      if (axis != StatsAxis.expense)
                        LinearProgressIndicator(
                          value: (s.minutes / maxMin).clamp(0.0, 1.0),
                          color: tday.chartMint,
                          backgroundColor: cs.surfaceContainerHighest,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(TdayRadius.xs),
                        ),
                      if (axis == StatsAxis.cross)
                        const SizedBox(height: TdaySpace.s4),
                      if (axis != StatsAxis.time)
                        LinearProgressIndicator(
                          value: (s.amountKrw / maxAmt).clamp(0.0, 1.0),
                          color: tday.chartSky,
                          backgroundColor: cs.surfaceContainerHighest,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(TdayRadius.xs),
                        ),
                    ],
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _DayHourHeatmapCard extends StatelessWidget {
  const _DayHourHeatmapCard({required this.cells});

  final List<HeatmapCell> cells;

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  static const _slots = ['00', '04', '08', '12', '16', '20'];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('요일 × 시간대 소비·활동 히트맵', style: text.titleMedium),
            const SizedBox(height: TdaySpace.s12),
            Row(
              children: [
                const SizedBox(width: 24),
                for (final slot in _slots)
                  Expanded(
                    child: Center(
                      child: Text(slot, style: text.labelSmall?.tabular),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s4),
            for (var wd = 0; wd < 7; wd++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(_weekdays[wd], style: text.labelSmall),
                    ),
                    for (var slot = 0; slot < 6; slot++)
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final cell = cells[wd * 6 + slot];
                            final alpha = 0.1 + cell.intensity * 0.85;
                            return Tooltip(
                              message:
                                  '${_weekdays[wd]} ${_slots[slot]}시: '
                                  '${formatDurationMinutes(cell.minutes)} · '
                                  '${formatKrw(cell.amountKrw)}',
                              child: Container(
                                height: 22,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cell.intensity == 0
                                      ? cs.surfaceContainerHighest
                                      : cs.primary.withValues(alpha: alpha),
                                  borderRadius: BorderRadius.circular(
                                    TdayRadius.xs,
                                  ),
                                ),
                              ),
                            );
                          },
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
