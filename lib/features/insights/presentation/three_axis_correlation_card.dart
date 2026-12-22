import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../theme/tday_theme.dart';

/// Weekly 3-axis correlation dual-bar + routine % pill card matching Figma `58:3127`.
class WeeklyThreeAxisCorrelationCard extends StatelessWidget {
  const WeeklyThreeAxisCorrelationCard({
    super.key,
    required this.store,
    required this.nowLocal,
  });

  final TdayStore store;
  final DateTime nowLocal;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final totalHabits = store.todos
        .where((t) => !t.isDeleted && t.type == TodoType.habit)
        .length;

    final days = List.generate(7, (i) {
      final day = todayStart.subtract(Duration(days: 6 - i));
      final next = day.add(const Duration(days: 1));
      const wd = ['월', '화', '수', '목', '금', '토', '일'];
      final dayKey = formatDateKey(day);

      var focusMinutes = 0;
      for (final block in store.activities) {
        final split = splitActivityByDay(block, useLocal: true);
        focusMinutes += split[day] ?? 0;
      }

      final spend = store.payments
          .where((p) {
            final t = p.timestampUtc.toLocal();
            return !t.isBefore(day) && t.isBefore(next) && !p.isCancelled;
          })
          .fold<int>(0, (sum, p) => sum + p.effectiveAmount);

      final doneHabits = store.habitLogs
          .where((l) => l.isCompleted && l.dateKey == dayKey)
          .map((l) => l.todoScheduleId)
          .toSet()
          .length;
      final routinePct = totalHabits <= 0
          ? 0
          : ((doneHabits / totalHabits) * 100).round().clamp(0, 100);

      return (
        label: wd[day.weekday - 1],
        focusMinutes: focusMinutes,
        spend: spend,
        routinePct: routinePct,
        isToday: day == todayStart,
      );
    });

    final maxFocus = days.fold<int>(
      60,
      (m, d) => d.focusMinutes > m ? d.focusMinutes : m,
    );
    final maxSpend = days.fold<int>(10000, (m, d) => d.spend > m ? d.spend : m);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: TdaySpace.s12,
              runSpacing: TdaySpace.s8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '지출 × 루틴 달성률 × 집중 시간 (주간 3축 상관 분석)',
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                Wrap(
                  spacing: TdaySpace.s12,
                  children: [
                    _LegendItem(color: cs.primary, label: '집중 시간'),
                    _LegendItem(color: tday.chartPeach, label: '지출'),
                    _LegendItem(color: tday.lavender, label: '루틴 달성률'),
                  ],
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s16),
            SizedBox(
              height: 148,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final d in days)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tday.lavender,
                                borderRadius: BorderRadius.circular(
                                  TdayRadius.xs,
                                ),
                              ),
                              child: Text(
                                '${d.routinePct}%',
                                style: tt.labelSmall?.tabular.copyWith(
                                  color: tday.onPastel,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Flexible(
                                    child: FractionallySizedBox(
                                      heightFactor: (d.focusMinutes / maxFocus)
                                          .clamp(0.1, 1.0),
                                      child: Container(
                                        width: 14,
                                        decoration: BoxDecoration(
                                          color: cs.primary,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(
                                                  TdayRadius.xs,
                                                ),
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: FractionallySizedBox(
                                      heightFactor: (d.spend / maxSpend).clamp(
                                        0.1,
                                        1.0,
                                      ),
                                      child: Container(
                                        width: 14,
                                        decoration: BoxDecoration(
                                          color: tday.chartPeach,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(
                                                  TdayRadius.xs,
                                                ),
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              d.label,
                              style: tt.labelSmall?.copyWith(
                                color: d.isToday
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                                fontWeight: d.isToday
                                    ? FontWeight.w700
                                    : FontWeight.w500,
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

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
