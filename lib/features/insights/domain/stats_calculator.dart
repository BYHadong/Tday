import '../../../core/domain/domain.dart';

/// Period filter for [StatsScreen].
enum StatsPeriod {
  weekly('주간'),
  monthly('월간'),
  yearly('연간'),
  custom('직접 선택');

  const StatsPeriod(this.label);
  final String label;
}

/// Axis filter for [StatsScreen].
enum StatsAxis {
  time('시간'),
  expense('지출'),
  cross('시간×지출');

  const StatsAxis(this.label);
  final String label;
}

/// Aggregated time and expense per category.
class CategoryStat {
  const CategoryStat({
    required this.category,
    required this.minutes,
    required this.amountKrw,
  });

  final Category category;
  final int minutes;
  final int amountKrw;
}

/// Single cell in the 7-day × 6-slot (4h each) heatmap.
class HeatmapCell {
  const HeatmapCell({
    required this.weekday,
    required this.slot,
    required this.minutes,
    required this.amountKrw,
    required this.intensity,
  });

  /// 0 = Monday .. 6 = Sunday.
  final int weekday;

  /// 0..5 (00-04, 04-08, 08-12, 12-16, 16-20, 20-24).
  final int slot;
  final int minutes;
  final int amountKrw;
  final double intensity;
}

/// Pure-Dart aggregator for SCR-007 statistics.
abstract final class StatsCalculator {
  static DateTime _cutoff(
    DateTime nowLocal,
    StatsPeriod period, {
    DateTime? customStart,
  }) {
    return switch (period) {
      StatsPeriod.weekly => nowLocal.subtract(const Duration(days: 7)),
      StatsPeriod.monthly => nowLocal.subtract(const Duration(days: 30)),
      StatsPeriod.yearly => nowLocal.subtract(const Duration(days: 365)),
      StatsPeriod.custom =>
        customStart ?? nowLocal.subtract(const Duration(days: 7)),
    };
  }

  static List<CategoryStat> computeCategoryStats({
    required List<ActivityBlock> activities,
    required List<PaymentLog> payments,
    required Map<String, Category> categoriesById,
    required StatsPeriod period,
    required DateTime nowLocal,
    StatsAxis axis = StatsAxis.cross,
    List<Subscription> subscriptions = const [],
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final cutoff = _cutoff(nowLocal, period, customStart: customStart);
    final endCutoff = period == StatsPeriod.custom ? customEnd : null;
    final minutesByCat = <String, int>{};
    final amountByCat = <String, int>{};

    for (final act in activities) {
      final local = act.startUtc.toLocal();
      if (local.isBefore(cutoff)) continue;
      if (endCutoff != null && local.isAfter(endCutoff)) continue;
      minutesByCat[act.categoryId] =
          (minutesByCat[act.categoryId] ?? 0) + act.durationMinutes;
    }

    for (final pay in payments) {
      final local = pay.timestampUtc.toLocal();
      if (local.isBefore(cutoff)) continue;
      if (endCutoff != null && local.isAfter(endCutoff)) continue;
      amountByCat[pay.categoryId] =
          (amountByCat[pay.categoryId] ?? 0) + pay.effectiveAmount;
    }

    if (axis != StatsAxis.time) {
      for (final sub in subscriptions) {
        if (!sub.isActive) continue;
        final monthlyBase = sub.monthlyEquivalentAmount;
        final scaled = switch (period) {
          StatsPeriod.weekly => (monthlyBase / 4.33).round(),
          StatsPeriod.monthly => monthlyBase,
          StatsPeriod.yearly => sub.yearlyEquivalentAmount,
          StatsPeriod.custom => monthlyBase,
        };
        amountByCat[sub.categoryId] =
            (amountByCat[sub.categoryId] ?? 0) + scaled;
      }
    }

    final catIds = {...minutesByCat.keys, ...amountByCat.keys};
    final stats = <CategoryStat>[];
    for (final id in catIds) {
      final cat = categoriesById[id];
      if (cat == null) continue;
      final minutes = minutesByCat[id] ?? 0;
      final amount = amountByCat[id] ?? 0;
      if (axis == StatsAxis.expense &&
          cat.type == CategoryType.time &&
          amount == 0) {
        continue;
      }
      if (axis == StatsAxis.time &&
          cat.type == CategoryType.expense &&
          minutes == 0) {
        continue;
      }
      stats.add(
        CategoryStat(category: cat, minutes: minutes, amountKrw: amount),
      );
    }
    stats.sort((a, b) => b.amountKrw.compareTo(a.amountKrw));
    return stats;
  }

  static List<HeatmapCell> computeHeatmap({
    required List<ActivityBlock> activities,
    required List<PaymentLog> payments,
    required StatsPeriod period,
    required StatsAxis axis,
    required DateTime nowLocal,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final cutoff = _cutoff(nowLocal, period, customStart: customStart);
    final endCutoff = period == StatsPeriod.custom ? customEnd : null;
    final minutesGrid = List.generate(7, (_) => List<int>.filled(6, 0));
    final amountGrid = List.generate(7, (_) => List<int>.filled(6, 0));

    for (final act in activities) {
      final local = act.startUtc.toLocal();
      if (local.isBefore(cutoff)) continue;
      if (endCutoff != null && local.isAfter(endCutoff)) continue;
      final wd = local.weekday - 1;
      final slot = local.hour ~/ 4;
      minutesGrid[wd][slot] += act.durationMinutes;
    }

    for (final pay in payments) {
      final local = pay.timestampUtc.toLocal();
      if (local.isBefore(cutoff)) continue;
      if (endCutoff != null && local.isAfter(endCutoff)) continue;
      final wd = local.weekday - 1;
      final slot = local.hour ~/ 4;
      amountGrid[wd][slot] += pay.effectiveAmount;
    }

    var maxScore = 1.0;
    for (var wd = 0; wd < 7; wd++) {
      for (var slot = 0; slot < 6; slot++) {
        final score = _cellScore(
          minutesGrid[wd][slot],
          amountGrid[wd][slot],
          axis,
        );
        if (score > maxScore) maxScore = score;
      }
    }

    final cells = <HeatmapCell>[];
    for (var wd = 0; wd < 7; wd++) {
      for (var slot = 0; slot < 6; slot++) {
        final m = minutesGrid[wd][slot];
        final a = amountGrid[wd][slot];
        final score = _cellScore(m, a, axis);
        cells.add(
          HeatmapCell(
            weekday: wd,
            slot: slot,
            minutes: m,
            amountKrw: a,
            intensity: (score / maxScore).clamp(0.0, 1.0),
          ),
        );
      }
    }
    return cells;
  }

  static double _cellScore(int minutes, int amountKrw, StatsAxis axis) {
    return switch (axis) {
      StatsAxis.time => minutes.toDouble(),
      StatsAxis.expense => amountKrw.toDouble(),
      StatsAxis.cross => minutes * 100.0 + amountKrw,
    };
  }
}
