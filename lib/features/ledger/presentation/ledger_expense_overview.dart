import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;

/// Unified transaction feed item for `지출 내역` (expense payment, refund, or
/// settled receivable inflow).
class LedgerFeedEntry {
  const LedgerFeedEntry.payment(PaymentLog this.payment) : debtLoan = null;

  const LedgerFeedEntry.inflow(DebtLoanRecord this.debtLoan) : payment = null;

  final PaymentLog? payment;
  final DebtLoanRecord? debtLoan;

  String get id =>
      payment != null ? 'pay_${payment!.id}' : 'debt_${debtLoan!.id}';

  bool get isInflow =>
      debtLoan != null ||
      (payment != null &&
          !payment!.isCancelled &&
          (payment!.isIncome ||
              (payment!.isRefund && payment!.effectiveAmount <= 0)));

  bool get isCancelled => payment?.isCancelled ?? false;

  DateTime get timestampLocal =>
      (payment?.timestampUtc ??
              debtLoan!.settledAtUtc ??
              debtLoan!.dueDateUtc ??
              debtLoan!.createdAtUtc)
          .toLocal();

  String get title =>
      payment?.merchant ?? '${debtLoan!.counterparty} · ${debtLoan!.title}';

  String get memo => (payment?.memo ?? debtLoan?.memo ?? '').trim();

  String get categoryId => payment?.categoryId ?? debtLoan!.categoryId;

  /// Positive amount for inflows; positive spend for expenses.
  int get displayMagnitude {
    if (debtLoan != null) return debtLoan!.amount;
    final p = payment!;
    if (p.isCancelled) return 0;
    if (p.isIncome) return p.amount;
    if (p.isRefund && p.effectiveAmount <= 0) {
      return p.refundedAmount > 0 ? p.refundedAmount : p.amount;
    }
    return p.effectiveAmount;
  }
}

/// Builds filtered [LedgerFeedEntry] list sorted newest-first.
List<LedgerFeedEntry> buildLedgerFeedEntries({
  required List<PaymentLog> payments,
  required List<DebtLoanRecord> debtLoans,
  required DateTime focusedMonth,
  required bool monthOnlyFilter,
  required DateTime? selectedDateFilter,
  required String searchQuery,
  required String selectedCategoryId,
  required String statusFilter,
}) {
  final q = searchQuery.trim().toLowerCase();
  final entries = <LedgerFeedEntry>[];

  bool matchesCommonFilters({
    required DateTime localTime,
    required String title,
    required String memo,
    required String categoryId,
  }) {
    if (selectedDateFilter != null) {
      if (localTime.year != selectedDateFilter.year ||
          localTime.month != selectedDateFilter.month ||
          localTime.day != selectedDateFilter.day) {
        return false;
      }
    } else if (monthOnlyFilter) {
      if (localTime.year != focusedMonth.year ||
          localTime.month != focusedMonth.month) {
        return false;
      }
    }
    if (q.isNotEmpty &&
        !title.toLowerCase().contains(q) &&
        !memo.toLowerCase().contains(q)) {
      return false;
    }
    if (selectedCategoryId != 'all' && categoryId != selectedCategoryId) {
      return false;
    }
    return true;
  }

  for (final p in payments) {
    if (p.isDeleted) continue;
    final local = p.timestampUtc.toLocal();
    if (!matchesCommonFilters(
      localTime: local,
      title: p.merchant,
      memo: p.memo,
      categoryId: p.categoryId,
    )) {
      continue;
    }
    final isFullRefund = p.isRefund && !p.isCancelled && p.effectiveAmount <= 0;
    if (statusFilter == 'normal' &&
        (p.isCancelled || p.isRefund || p.isIncome || isFullRefund)) {
      continue;
    }
    if (statusFilter == 'inflow' && !p.isRefund && !p.isIncome) {
      continue;
    }
    if (statusFilter == 'dutch' && !p.isDutchPay) {
      continue;
    }
    if (statusFilter == 'cancelled' && !p.isCancelled && !p.isRefund) {
      continue;
    }
    if (statusFilter == 'review' && !p.lowConfidenceReview) {
      continue;
    }
    entries.add(LedgerFeedEntry.payment(p));
  }

  if (statusFilter == 'all' || statusFilter == 'inflow') {
    for (final d in debtLoans) {
      if (!d.isReceivable || !d.isSettled) continue;
      final local = (d.settledAtUtc ?? d.dueDateUtc ?? d.createdAtUtc)
          .toLocal();
      final title = '${d.counterparty} · ${d.title}';
      if (!matchesCommonFilters(
        localTime: local,
        title: title,
        memo: d.memo ?? '',
        categoryId: d.categoryId,
      )) {
        continue;
      }
      entries.add(LedgerFeedEntry.inflow(d));
    }
  }

  entries.sort((a, b) => b.timestampLocal.compareTo(a.timestampLocal));
  return entries;
}

/// Category share item for the segmented spend bar and legend.
class CategorySpendSlice {
  const CategorySpendSlice({
    required this.categoryId,
    required this.label,
    required this.amount,
    required this.ratio,
    required this.color,
    this.isOther = false,
  });

  final String categoryId;
  final String label;
  final int amount;
  final double ratio;
  final Color color;
  final bool isOther;
}

/// Computes Top 3 category slices + optional `그 외` slice for [focusedMonth].
List<CategorySpendSlice> computeMonthlyCategorySlices({
  required List<PaymentLog> payments,
  required List<Category> categories,
  required DateTime focusedMonth,
  required TdayColors tday,
  required ColorScheme scheme,
}) {
  final totals = <String, int>{};
  for (final p in payments) {
    if (p.isDeleted || p.isCancelled) continue;
    final local = p.timestampUtc.toLocal();
    if (local.year != focusedMonth.year || local.month != focusedMonth.month) {
      continue;
    }
    final amt = p.effectiveAmount;
    if (amt <= 0) continue;
    totals[p.categoryId] = (totals[p.categoryId] ?? 0) + amt;
  }

  final grandTotal = totals.values.fold<int>(0, (s, v) => s + v);
  if (grandTotal <= 0) return const [];

  final sorted = totals.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final palette = [
    tday.chartSky,
    tday.chartMint,
    tday.chartPeach,
    tday.chartLavender,
  ];

  final slices = <CategorySpendSlice>[];
  var otherSum = 0;
  for (var i = 0; i < sorted.length; i++) {
    final e = sorted[i];
    if (i < 3) {
      final catName =
          categories
              .where((c) => c.id == e.key)
              .map((c) => c.name)
              .firstOrNull ??
          '기타';
      slices.add(
        CategorySpendSlice(
          categoryId: e.key,
          label: catName,
          amount: e.value,
          ratio: e.value / grandTotal,
          color: palette[i % palette.length],
        ),
      );
    } else {
      otherSum += e.value;
    }
  }
  if (otherSum > 0) {
    slices.add(
      CategorySpendSlice(
        categoryId: '__other__',
        label: '그 외',
        amount: otherSum,
        ratio: otherSum / grandTotal,
        color: scheme.outlineVariant,
        isOther: true,
      ),
    );
  }
  return slices;
}

/// Computes `(currentTotal, previousTotal, diff)` comparing [focusedMonth] with
/// the preceding month (same day-of-month pace when viewing the current month).
({int currentTotal, int previousTotal, int diff})
computePreviousMonthComparison({
  required List<PaymentLog> payments,
  required DateTime focusedMonth,
  required DateTime nowLocal,
}) {
  final prevMonth = DateTime(focusedMonth.year, focusedMonth.month - 1, 1);
  final isCurrentMonth =
      focusedMonth.year == nowLocal.year &&
      focusedMonth.month == nowLocal.month;
  final maxDayForPace = isCurrentMonth ? nowLocal.day : 31;

  var curr = 0;
  var prev = 0;
  for (final p in payments) {
    if (p.isDeleted || p.isCancelled) continue;
    final amt = p.effectiveAmount;
    if (amt <= 0) continue;
    final local = p.timestampUtc.toLocal();
    if (local.year == focusedMonth.year && local.month == focusedMonth.month) {
      curr += amt;
    } else if (local.year == prevMonth.year &&
        local.month == prevMonth.month &&
        local.day <= maxDayForPace) {
      prev += amt;
    }
  }
  return (currentTotal: curr, previousTotal: prev, diff: curr - prev);
}

/// Daily `(spend, inflow)` totals keyed by `day (1..31)` for [focusedMonth].
Map<int, ({int spend, int inflow})> computeDailyLedgerTotals({
  required List<PaymentLog> payments,
  required List<DebtLoanRecord> debtLoans,
  required DateTime focusedMonth,
}) {
  final map = <int, ({int spend, int inflow})>{};

  void addDay(int day, {int spend = 0, int inflow = 0}) {
    final prev = map[day] ?? (spend: 0, inflow: 0);
    map[day] = (spend: prev.spend + spend, inflow: prev.inflow + inflow);
  }

  for (final p in payments) {
    if (p.isDeleted || p.isCancelled) continue;
    final local = p.timestampUtc.toLocal();
    if (local.year != focusedMonth.year || local.month != focusedMonth.month) {
      continue;
    }
    if (p.isIncome) {
      addDay(local.day, inflow: p.amount);
    } else if (p.isRefund && p.effectiveAmount <= 0) {
      addDay(
        local.day,
        inflow: p.refundedAmount > 0 ? p.refundedAmount : p.amount,
      );
    } else if (p.effectiveAmount > 0) {
      addDay(local.day, spend: p.effectiveAmount);
      if (p.isRefund && p.refundedAmount > 0) {
        addDay(local.day, inflow: p.refundedAmount);
      }
    }
  }

  for (final d in debtLoans) {
    if (!d.isReceivable || !d.isSettled) continue;
    final local = (d.settledAtUtc ?? d.dueDateUtc ?? d.createdAtUtc).toLocal();
    if (local.year != focusedMonth.year || local.month != focusedMonth.month) {
      continue;
    }
    addDay(local.day, inflow: d.amount);
  }

  return map;
}

/// Toss-inspired Tday Luminous hero overview card with month stepper,
/// MoM comparison, category proportion bar, and collapsible spend calendar.
class TdayLedgerOverviewHeroCard extends StatelessWidget {
  const TdayLedgerOverviewHeroCard({
    super.key,
    required this.focusedMonth,
    required this.nowLocal,
    required this.payments,
    required this.debtLoans,
    required this.categories,
    required this.budgetLimit,
    required this.selectedCategoryId,
    required this.selectedDateFilter,
    required this.calendarExpanded,
    required this.onChangeMonth,
    required this.onPickMonth,
    required this.onOpenStats,
    required this.onToggleCategory,
    required this.onToggleCalendarExpanded,
    required this.onSelectDate,
  });

  final DateTime focusedMonth;
  final DateTime nowLocal;
  final List<PaymentLog> payments;
  final List<DebtLoanRecord> debtLoans;
  final List<Category> categories;
  final int budgetLimit;
  final String selectedCategoryId;
  final DateTime? selectedDateFilter;
  final bool calendarExpanded;
  final ValueChanged<int> onChangeMonth;
  final VoidCallback onPickMonth;
  final VoidCallback onOpenStats;
  final ValueChanged<String> onToggleCategory;
  final VoidCallback onToggleCalendarExpanded;
  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final comparison = computePreviousMonthComparison(
      payments: payments,
      focusedMonth: focusedMonth,
      nowLocal: nowLocal,
    );
    final totalSpent = comparison.currentTotal;
    final slices = computeMonthlyCategorySlices(
      payments: payments,
      categories: categories,
      focusedMonth: focusedMonth,
      tday: tday,
      scheme: cs,
    );
    final dailyTotals = computeDailyLedgerTotals(
      payments: payments,
      debtLoans: debtLoans,
      focusedMonth: focusedMonth,
    );

    final monthLabel = focusedMonth.year == nowLocal.year
        ? '${focusedMonth.month}월'
        : '${focusedMonth.year}년 ${focusedMonth.month}월';

    final budgetPct = budgetLimit > 0
        ? ((totalSpent / budgetLimit) * 100).round()
        : null;

    final diff = comparison.diff;
    final prevTotal = comparison.previousTotal;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
        side: BorderSide(color: tday.luminousBorder.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  key: const ValueKey('ledger_prev_month_btn'),
                  tooltip: '이전 달',
                  onPressed: () => onChangeMonth(-1),
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: EdgeInsets.zero,
                ),
                InkWell(
                  key: const ValueKey('ledger_month_picker_btn'),
                  onTap: onPickMonth,
                  borderRadius: BorderRadius.circular(TdayRadius.sm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s8,
                      vertical: TdaySpace.s4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          monthLabel,
                          style: tt.titleMedium?.tabular.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('ledger_next_month_btn'),
                  tooltip: '다음 달',
                  onPressed: () => onChangeMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      totalSpent > 0 ? formatKrw(-totalSpent) : '0원',
                      key: const ValueKey('ledger_hero_total_amount'),
                      style: TdayTypography.numberLarge.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s4),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (prevTotal > 0 || totalSpent > 0)
                  Text.rich(
                    TextSpan(
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      children: [
                        if (prevTotal == 0)
                          const TextSpan(text: '이번 달 지출 시작')
                        else if (diff == 0)
                          const TextSpan(text: '지난달과 같은 수준')
                        else ...[
                          const TextSpan(text: '지난달보다 '),
                          TextSpan(
                            text: formatKrw(diff.abs()),
                            style: TextStyle(
                              color: diff > 0 ? cs.error : tday.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(text: diff > 0 ? ' 더 쓰는 중' : ' 덜 쓰는 중'),
                        ],
                      ],
                    ),
                  )
                else
                  Text(
                    budgetLimit <= 0
                        ? '정산·예산 탭에서 목표 예산을 설정하세요'
                        : '예산 ${formatKrw(budgetLimit)}',
                    style: tt.bodySmall?.tabular.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                if (budgetPct != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: budgetPct >= 100
                          ? cs.errorContainer
                          : tday.sky.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(TdayRadius.xs),
                    ),
                    child: Text(
                      '예산 $budgetPct%',
                      style: tt.labelSmall?.tabular.copyWith(
                        color: budgetPct >= 100
                            ? cs.onErrorContainer
                            : cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            ClipRRect(
              borderRadius: BorderRadius.circular(TdayRadius.full),
              child: SizedBox(
                height: 12,
                child: slices.isEmpty
                    ? ColoredBox(color: cs.surfaceContainerHighest)
                    : Row(
                        children: [
                          for (var i = 0; i < slices.length; i++) ...[
                            if (i > 0) const SizedBox(width: 2),
                            Expanded(
                              flex: math.max(
                                1,
                                (slices[i].ratio * 1000).round(),
                              ),
                              child: ColoredBox(color: slices[i].color),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
            if (slices.isNotEmpty) ...[
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s12,
                runSpacing: TdaySpace.s4,
                children: [
                  for (final s in slices)
                    InkWell(
                      onTap: s.isOther
                          ? null
                          : () => onToggleCategory(
                              selectedCategoryId == s.categoryId
                                  ? 'all'
                                  : s.categoryId,
                            ),
                      borderRadius: BorderRadius.circular(TdayRadius.xs),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: s.color,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              s.label,
                              style: tt.labelSmall?.copyWith(
                                fontWeight: selectedCategoryId == s.categoryId
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: selectedCategoryId == s.categoryId
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: TdaySpace.s12),
            const Divider(height: 1),
            const SizedBox(height: TdaySpace.s12),
            _LedgerSpendCalendarStrip(
              focusedMonth: focusedMonth,
              nowLocal: nowLocal,
              selectedDateFilter: selectedDateFilter,
              expanded: calendarExpanded,
              dailyTotals: dailyTotals,
              onSelectDate: onSelectDate,
              onToggleExpanded: onToggleCalendarExpanded,
            ),
          ],
        ),
      ),
    );
  }
}

class _LedgerSpendCalendarStrip extends StatelessWidget {
  const _LedgerSpendCalendarStrip({
    required this.focusedMonth,
    required this.nowLocal,
    required this.selectedDateFilter,
    required this.expanded,
    required this.dailyTotals,
    required this.onSelectDate,
    required this.onToggleExpanded,
  });

  final DateTime focusedMonth;
  final DateTime nowLocal;
  final DateTime? selectedDateFilter;
  final bool expanded;
  final Map<int, ({int spend, int inflow})> dailyTotals;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onToggleExpanded;

  List<List<DateTime?>> _buildMonthWeeks() {
    final first = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final leading = first.weekday % 7;
    final daysInMonth = DateTime(
      focusedMonth.year,
      focusedMonth.month + 1,
      0,
    ).day;
    final totalCells = ((leading + daysInMonth) / 7).ceil() * 7;
    final weeks = <List<DateTime?>>[];
    for (var i = 0; i < totalCells; i += 7) {
      weeks.add(
        List.generate(7, (col) {
          final dayNum = (i + col) - leading + 1;
          if (dayNum < 1 || dayNum > daysInMonth) return null;
          return DateTime(focusedMonth.year, focusedMonth.month, dayNum);
        }),
      );
    }
    return weeks;
  }

  List<DateTime?> _pickCollapsedWeek(List<List<DateTime?>> weeks) {
    final anchor =
        selectedDateFilter != null &&
            selectedDateFilter!.year == focusedMonth.year &&
            selectedDateFilter!.month == focusedMonth.month
        ? selectedDateFilter!.day
        : (nowLocal.year == focusedMonth.year &&
                  nowLocal.month == focusedMonth.month
              ? nowLocal.day
              : 1);
    for (final w in weeks) {
      if (w.any((d) => d?.day == anchor)) return w;
    }
    return weeks.first;
  }

  String _formatCellAmount(
    int amount, {
    required bool isInflow,
    required bool compact,
  }) {
    final prefix = isInflow ? '+' : '-';
    if (compact && amount >= 10000) {
      final man = amount / 10000;
      final label = amount % 10000 == 0
          ? '${man.toInt()}만'
          : '${man.toStringAsFixed(1)}만';
      return '$prefix$label';
    }
    final digits = amount.toString();
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    return '$prefix$buf';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const weekdays = ['일', '월', '화', '수', '목', '금', '토'];
    final allWeeks = _buildMonthWeeks();
    final visibleWeeks = expanded ? allWeeks : [_pickCollapsedWeek(allWeeks)];

    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = constraints.maxWidth / 7;
        final compactCell = colWidth < 56;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (var i = 0; i < weekdays.length; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekdays[i],
                        style: tt.labelSmall?.copyWith(
                          color: i == 0
                              ? cs.error
                              : (i == 6 ? cs.primary : cs.onSurfaceVariant),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s4),
            AnimatedSize(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                children: [
                  for (final week in visibleWeeks)
                    Padding(
                      padding: const EdgeInsets.only(top: TdaySpace.s4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final day in week)
                            Expanded(
                              child: day == null
                                  ? const SizedBox(height: 52)
                                  : _buildDayCell(
                                      context,
                                      day: day,
                                      compact: compactCell,
                                      cs: cs,
                                      tt: tt,
                                      tday: tday,
                                    ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: TdaySpace.s4),
            Center(
              child: InkWell(
                key: const ValueKey('ledger_calendar_expand_btn'),
                onTap: onToggleExpanded,
                borderRadius: BorderRadius.circular(TdayRadius.full),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s16,
                    vertical: TdaySpace.s4,
                  ),
                  child: Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDayCell(
    BuildContext context, {
    required DateTime day,
    required bool compact,
    required ColorScheme cs,
    required TextTheme tt,
    required TdayColors tday,
  }) {
    final isToday =
        day.year == nowLocal.year &&
        day.month == nowLocal.month &&
        day.day == nowLocal.day;
    final isSelected =
        selectedDateFilter != null &&
        day.year == selectedDateFilter!.year &&
        day.month == selectedDateFilter!.month &&
        day.day == selectedDateFilter!.day;
    final totals = dailyTotals[day.day];
    final inflow = totals?.inflow ?? 0;
    final spend = totals?.spend ?? 0;

    return InkWell(
      key: ValueKey('ledger_cal_day_${day.day}'),
      onTap: () => onSelectDate(day),
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected
                      ? cs.primary
                      : (isToday ? tday.sky : Colors.transparent),
                ),
                child: Text(
                  '${day.day}',
                  style: tt.labelMedium?.tabular.copyWith(
                    fontWeight: (isSelected || isToday)
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: isSelected
                        ? cs.onPrimary
                        : (isToday ? cs.primary : cs.onSurface),
                  ),
                ),
              ),
              if (inflow > 0) ...[
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _formatCellAmount(inflow, isInflow: true, compact: compact),
                    maxLines: 1,
                    softWrap: false,
                    style: tt.labelSmall?.tabular.copyWith(
                      fontSize: 10,
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              if (spend > 0) ...[
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _formatCellAmount(spend, isInflow: false, compact: compact),
                    maxLines: 1,
                    softWrap: false,
                    style: tt.labelSmall?.tabular.copyWith(
                      fontSize: 10,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal sub-filter bar & search strip for `지출 내역`.
class LedgerExpenseFilterStrip extends StatelessWidget {
  const LedgerExpenseFilterStrip({
    super.key,
    required this.isDesktop,
    required this.categories,
    required this.selectedCategoryId,
    required this.statusFilter,
    required this.selectedDateFilter,
    required this.reviewCount,
    required this.desktopTableMode,
    required this.selectedIds,
    required this.onSearchChanged,
    required this.onStatusChanged,
    required this.onCategoryChanged,
    required this.onClearDateFilter,
    required this.onToggleDesktopTableMode,
    required this.onBulkChangeCategory,
    required this.onBulkDeleteSelected,
  });

  final bool isDesktop;
  final List<Category> categories;
  final String selectedCategoryId;
  final String statusFilter;
  final DateTime? selectedDateFilter;
  final int reviewCount;
  final bool desktopTableMode;
  final Set<String> selectedIds;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onStatusChanged;
  final ValueChanged<String> onCategoryChanged;
  final VoidCallback onClearDateFilter;
  final ValueChanged<bool> onToggleDesktopTableMode;
  final ValueChanged<String> onBulkChangeCategory;
  final VoidCallback onBulkDeleteSelected;

  Future<void> _openCategoryFilterDialog(
    BuildContext context,
    List<Category> expenseCats,
  ) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (dlgCtx) {
        final cs = Theme.of(dlgCtx).colorScheme;
        final tt = Theme.of(dlgCtx).textTheme;
        final isAll = selectedCategoryId == 'all';
        return AlertDialog(
          title: const Text('카테고리 필터'),
          contentPadding: const EdgeInsets.fromLTRB(
            TdaySpace.s24,
            TdaySpace.s16,
            TdaySpace.s24,
            TdaySpace.s8,
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 380),
                    child: Material(
                      type: MaterialType.transparency,
                      clipBehavior: Clip.hardEdge,
                      child: SingleChildScrollView(
                        clipBehavior: Clip.hardEdge,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              key: const ValueKey('ledger_cat_option_all'),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  TdayRadius.md,
                                ),
                                side: BorderSide(
                                  color: isAll ? cs.primary : cs.outlineVariant,
                                  width: isAll ? 1.5 : 1,
                                ),
                              ),
                              tileColor: isAll
                                  ? cs.primaryContainer.withValues(alpha: 0.45)
                                  : null,
                              leading: CircleAvatar(
                                radius: 16,
                                backgroundColor: cs.primaryContainer,
                                child: Icon(
                                  Icons.apps_rounded,
                                  size: 18,
                                  color: cs.onPrimaryContainer,
                                ),
                              ),
                              title: Text(
                                '전체 카테고리',
                                style: tt.bodyMedium?.copyWith(
                                  fontWeight: isAll
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              trailing: isAll
                                  ? Icon(Icons.check_rounded, color: cs.primary)
                                  : null,
                              onTap: () => Navigator.of(dlgCtx).pop('all'),
                            ),
                            const SizedBox(height: TdaySpace.s8),
                            for (final c in expenseCats) ...[
                              Builder(
                                builder: (_) {
                                  final selected = selectedCategoryId == c.id;
                                  return Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: TdaySpace.s8,
                                    ),
                                    child: ListTile(
                                      key: ValueKey(
                                        'ledger_cat_option_${c.id}',
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          TdayRadius.md,
                                        ),
                                        side: BorderSide(
                                          color: selected
                                              ? cs.primary
                                              : cs.outlineVariant,
                                          width: selected ? 1.5 : 1,
                                        ),
                                      ),
                                      tileColor: selected
                                          ? cs.primaryContainer.withValues(
                                              alpha: 0.45,
                                            )
                                          : null,
                                      leading: TdayCategoryBadgeAvatar(
                                        tone: c.tone,
                                        iconName: c.iconName,
                                        categoryName: c.name,
                                        size: 32,
                                      ),
                                      title: Text(
                                        c.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: tt.bodyMedium?.copyWith(
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                      trailing: selected
                                          ? Icon(
                                              Icons.check_rounded,
                                              color: cs.primary,
                                            )
                                          : null,
                                      onTap: () =>
                                          Navigator.of(dlgCtx).pop(c.id),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                const Divider(height: 1),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: const Text('닫기'),
            ),
          ],
        );
      },
    );
    if (picked != null) {
      onCategoryChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final expenseCats = categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    final selectedCatName = selectedCategoryId == 'all'
        ? '전체'
        : (expenseCats
                  .where((c) => c.id == selectedCategoryId)
                  .firstOrNull
                  ?.name ??
              '전체');

    final statusTabs = <(String, String)>[
      ('all', '전체'),
      ('normal', '일반 지출'),
      ('inflow', '입금·환불'),
      ('dutch', '더치페이'),
      ('cancelled', '취소'),
      if (reviewCount > 0 || statusFilter == 'review')
        ('review', '검토 ($reviewCount)'),
    ];

    final statusChips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < statusTabs.length; i++) ...[
            if (i > 0) const SizedBox(width: TdaySpace.s8),
            ChoiceChip(
              key: ValueKey('ledger_status_chip_${statusTabs[i].$1}'),
              label: Text(statusTabs[i].$2),
              selected: statusFilter == statusTabs[i].$1,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onStatusChanged(statusTabs[i].$1),
            ),
          ],
        ],
      ),
    );

    final searchField = SizedBox(
      width: isDesktop ? 220 : double.infinity,
      height: 36,
      child: TextField(
        style: tt.bodySmall,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search, size: 18),
          hintText: '가맹점, 메모 검색',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s12,
            vertical: 8,
          ),
          filled: true,
          fillColor: cs.surfaceContainerLowest,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(TdayRadius.full),
            borderSide: BorderSide(color: cs.outlineVariant),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(TdayRadius.full),
            borderSide: BorderSide(color: cs.outlineVariant),
          ),
        ),
        onChanged: onSearchChanged,
      ),
    );

    final secondaryPills = Wrap(
      spacing: TdaySpace.s8,
      runSpacing: TdaySpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tooltip(
          message: '카테고리 필터',
          child: InkWell(
            key: const ValueKey('ledger_category_filter_button'),
            borderRadius: BorderRadius.circular(TdayRadius.full),
            onTap: () => _openCategoryFilterDialog(context, expenseCats),
            child: _StripPillLabel(text: '카테고리: $selectedCatName'),
          ),
        ),
        if (selectedDateFilter != null)
          InputChip(
            key: const ValueKey('ledger_selected_date_chip'),
            label: Text(
              '${selectedDateFilter!.month}월 ${selectedDateFilter!.day}일',
            ),
            onDeleted: onClearDateFilter,
            visualDensity: VisualDensity.compact,
          ),
        if (isDesktop)
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.view_agenda_outlined, size: 16),
                label: KeyedSubtree(
                  key: ValueKey('ledger_view_mode_feed_btn'),
                  child: Text('피드'),
                ),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.table_chart_outlined, size: 16),
                label: KeyedSubtree(
                  key: ValueKey('ledger_view_mode_table_btn'),
                  child: Text('표'),
                ),
              ),
            ],
            selected: {desktopTableMode},
            onSelectionChanged: (next) => onToggleDesktopTableMode(next.first),
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
      ],
    );

    final bulkActions = selectedIds.isEmpty
        ? null
        : Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '선택 ${selectedIds.length}건',
                style: tt.labelMedium?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              PopupMenuButton<String>(
                onSelected: onBulkChangeCategory,
                itemBuilder: (_) => expenseCats
                    .map((c) => PopupMenuItem(value: c.id, child: Text(c.name)))
                    .toList(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: tday.sky,
                    borderRadius: BorderRadius.circular(TdayRadius.full),
                  ),
                  child: Text(
                    '카테고리 일괄 변경',
                    style: tt.labelMedium?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              TdayAuthoringDestructiveButton(
                label: '선택 삭제 (${selectedIds.length}건)',
                tooltip: '선택한 지출 삭제',
                onPressed: onBulkDeleteSelected,
              ),
            ],
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        statusChips,
        const SizedBox(height: TdaySpace.s8),
        if (isDesktop)
          Row(
            children: [
              searchField,
              const SizedBox(width: TdaySpace.s12),
              Expanded(child: secondaryPills),
            ],
          )
        else ...[
          searchField,
          const SizedBox(height: TdaySpace.s8),
          secondaryPills,
        ],
        if (bulkActions != null) ...[
          const SizedBox(height: TdaySpace.s8),
          Align(alignment: Alignment.centerRight, child: bulkActions),
        ],
      ],
    );
  }
}

class _StripPillLabel extends StatelessWidget {
  const _StripPillLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.full),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: tt.labelMedium?.copyWith(
              color: cs.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// Toss-inspired Tday Luminous date-grouped transaction feed (`23일 수요일` headers).
class LedgerDateGroupedFeed extends StatelessWidget {
  const LedgerDateGroupedFeed({
    super.key,
    required this.entries,
    required this.categories,
    required this.showMonthInDateHeader,
    required this.onTapPayment,
    required this.onTapDebtLoan,
    this.scrollable = false,
  });

  final List<LedgerFeedEntry> entries;
  final List<Category> categories;
  final bool showMonthInDateHeader;
  final ValueChanged<PaymentLog> onTapPayment;
  final ValueChanged<DebtLoanRecord> onTapDebtLoan;
  final bool scrollable;

  static const _weekdays = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일'];

  String _formatKoreanDateHeader(DateTime d) {
    final weekday = _weekdays[d.weekday - 1];
    if (showMonthInDateHeader) {
      return '${d.month}월 ${d.day}일 $weekday';
    }
    return '${d.day}일 $weekday';
  }

  Category? _categoryOf(String categoryId) {
    for (final c in categories) {
      if (c.id == categoryId) return c;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(TdaySpace.s24),
        child: Center(child: Text('조건에 맞는 지출 내역이 없습니다.')),
      );
    }

    final grouped = <String, List<LedgerFeedEntry>>{};
    for (final e in entries) {
      final key = formatDateKey(e.timestampLocal);
      grouped.putIfAbsent(key, () => []).add(e);
    }
    final keys = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    return Scrollbar(
      child: ListView.builder(
        shrinkWrap: !scrollable,
        physics: scrollable ? null : const NeverScrollableScrollPhysics(),
        padding: scrollable
            ? const EdgeInsets.only(bottom: TdaySpace.listBottom)
            : EdgeInsets.zero,
        itemCount: keys.length,
        itemBuilder: (context, index) {
          final dateKey = keys[index];
          final items = grouped[dateKey]!;
          final headerDate = items.first.timestampLocal;
          final daySpend = items
              .where((e) => !e.isInflow && !e.isCancelled)
              .fold<int>(0, (sum, e) => sum + e.displayMagnitude);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TdaySpace.s4,
                  TdaySpace.s12,
                  TdaySpace.s4,
                  TdaySpace.s8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatKoreanDateHeader(headerDate),
                      style: tt.labelLarge?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (daySpend > 0)
                      Text(
                        formatKrw(-daySpend),
                        style: tt.labelMedium?.tabular.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(TdayRadius.xl),
                  side: BorderSide(color: cs.outlineVariant),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 64),
                      _LedgerFeedRowTile(
                        entry: items[i],
                        category: _categoryOf(items[i].categoryId),
                        onTap: () {
                          final item = items[i];
                          if (item.payment != null) {
                            onTapPayment(item.payment!);
                          } else if (item.debtLoan != null) {
                            onTapDebtLoan(item.debtLoan!);
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LedgerFeedRowTile extends StatelessWidget {
  const _LedgerFeedRowTile({
    required this.entry,
    required this.category,
    required this.onTap,
  });

  final LedgerFeedEntry entry;
  final Category? category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final local = entry.timestampLocal;
    final timeText =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final categoryName = category?.name ?? '기타';

    final String subtitleText;
    if (entry.debtLoan != null) {
      subtitleText = '돈 받기 · 정산 완료 · $timeText';
    } else {
      final p = entry.payment!;
      final statusNote = p.isCancelled
          ? '취소됨'
          : p.isIncome
          ? '입금'
          : p.isRefund
          ? '환불'
          : p.isDutchPay
          ? '더치페이 · 내 부담'
          : categoryName;
      subtitleText = '$statusNote · $timeText';
    }

    final Widget leadingAvatar;
    if (entry.isCancelled) {
      leadingAvatar = CircleAvatar(
        radius: 20,
        backgroundColor: cs.surfaceContainerHighest,
        child: Icon(Icons.cancel_outlined, color: cs.outline, size: 20),
      );
    } else if (entry.isInflow) {
      leadingAvatar = CircleAvatar(
        radius: 20,
        backgroundColor: tday.sky,
        child: Icon(Icons.south_west_rounded, color: cs.primary, size: 20),
      );
    } else {
      leadingAvatar = TdayCategoryBadgeAvatar(
        tone: category?.tone ?? TdayTone.lavender,
        iconName: category?.iconName ?? 'label',
        categoryName: categoryName,
        size: 40,
      );
    }

    final amountText = entry.isCancelled
        ? '0원'
        : entry.isInflow
        ? '+${formatKrw(entry.displayMagnitude)}'
        : formatKrw(-entry.displayMagnitude);

    final amountColor = entry.isCancelled
        ? cs.outline
        : (entry.isInflow ? cs.primary : cs.onSurface);

    final p = entry.payment;
    final String? subAmountNote;
    if (p != null &&
        !p.isCancelled &&
        p.isRefund &&
        p.effectiveAmount > 0 &&
        p.refundedAmount > 0) {
      subAmountNote = '+${formatKrw(p.refundedAmount)} 환불';
    } else if (p != null && p.isDutchPay && !p.isDutchSettled) {
      final total = p.originalTotalAmount ?? p.amount;
      final recv = math.max(0, total - p.effectiveAmount);
      subAmountNote = recv > 0 ? '받을 돈 +${formatKrw(recv)}' : null;
    } else {
      subAmountNote = null;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.xl),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s16,
          vertical: TdaySpace.s12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            leadingAvatar,
            const SizedBox(width: TdaySpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: TdaySpace.s4,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          decoration: entry.isCancelled
                              ? TextDecoration.lineThrough
                              : null,
                          color: entry.isCancelled ? cs.outline : cs.onSurface,
                        ),
                      ),
                      if (p?.lowConfidenceReview == true)
                        const TdayAiBadge(sourceVersion: SourceVersion.aiDraft),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodySmall?.tabular.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  if (entry.memo.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      entry.memo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: TdaySpace.s12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  amountText,
                  style: TdayTypography.numberMedium.copyWith(
                    fontWeight: FontWeight.w800,
                    color: amountColor,
                    decoration: entry.isCancelled
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                if (subAmountNote != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subAmountNote,
                    style: tt.labelSmall?.tabular.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
