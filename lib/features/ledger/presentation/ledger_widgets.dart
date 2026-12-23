import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;

/// Monthly budget summary card shown at the top of the expense tab.
class LedgerBudgetSummaryCard extends StatelessWidget {
  const LedgerBudgetSummaryCard({
    super.key,
    required this.monthLabel,
    required this.spentAmount,
    required this.budgetLimit,
  });

  final String monthLabel;
  final int spentAmount;
  final int budgetLimit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = budgetLimit <= 0 ? 0.0 : (spentAmount / budgetLimit);
    final percent = (ratio * 100).round();
    final progressColor = ratio >= 1.0
        ? scheme.error
        : ratio >= 0.8
        ? scheme.tertiary
        : scheme.primary;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        side: BorderSide(
          color: context.tdayColors.luminousBorder.withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$monthLabel 지출',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: TdaySpace.s4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatKrw(spentAmount),
                      style: TdayTypography.numberLarge,
                    ),
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                Text(
                  budgetLimit <= 0 ? '예산 미설정' : '예산 ${formatKrw(budgetLimit)}',
                  style: Theme.of(context).textTheme.bodySmall?.tabular
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(TdayRadius.full),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0),
                  minHeight: 8,
                  color: progressColor,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            Text(
              budgetLimit <= 0 ? '정산·예산 탭에서 목표 예산을 설정하세요' : '예산의 $percent% 사용',
              style: Theme.of(context).textTheme.bodySmall?.tabular
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// Banner alerting the user to low-confidence LLM-parsed payments.
class LowConfidenceReviewBanner extends StatelessWidget {
  const LowConfidenceReviewBanner({
    super.key,
    required this.count,
    required this.onTap,
  });

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.tertiaryContainer,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s16,
            vertical: TdaySpace.s12,
          ),
          child: Row(
            children: [
              Icon(
                Icons.fact_check_outlined,
                color: scheme.onTertiaryContainer,
              ),
              const SizedBox(width: TdaySpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '검토 필요 $count건',
                      style: Theme.of(context).textTheme.titleSmall?.tabular
                          .copyWith(color: scheme.onTertiaryContainer),
                    ),
                    Text(
                      'AI가 확신하지 못한 결제를 확인해 주세요',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onTertiaryContainer),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(TdayRadius.full),
                ),
                child: Text(
                  '검토하기',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onTertiaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mobile/tablet date-grouped payment cards.
class PaymentDateGroupList extends StatelessWidget {
  const PaymentDateGroupList({
    super.key,
    required this.payments,
    required this.categories,
    required this.onTapPayment,
    this.scrollable = false,
  });

  final List<PaymentLog> payments;
  final List<Category> categories;
  final ValueChanged<PaymentLog> onTapPayment;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(TdaySpace.s24),
        child: Center(child: Text('조건에 맞는 지출 내역이 없습니다.')),
      );
    }

    final grouped = <String, List<PaymentLog>>{};
    for (final p in payments) {
      final key = formatDateKey(p.timestampUtc.toLocal());
      grouped.putIfAbsent(key, () => []).add(p);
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
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
                child: Text(
                  dateKey,
                  style: Theme.of(context).textTheme.titleSmall?.tabular,
                ),
              ),
              Card(
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _PaymentRowTile(
                        payment: items[i],
                        category: _categoryOf(items[i].categoryId),
                        onTap: () => onTapPayment(items[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
            ],
          );
        },
      ),
    );
  }

  Category? _categoryOf(String categoryId) {
    for (final c in categories) {
      if (c.id == categoryId) return c;
    }
    return null;
  }
}

class _PaymentRowTile extends StatelessWidget {
  const _PaymentRowTile({
    required this.payment,
    required this.category,
    required this.onTap,
  });

  final PaymentLog payment;
  final Category? category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final categoryName = category?.name ?? '기타';
    final local = payment.timestampUtc.toLocal();
    final timeText =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final statusNote = payment.isCancelled
        ? '취소됨'
        : payment.isRefund
        ? '환불'
        : payment.isDutchPay
        ? '내 부담금'
        : categoryName;

    return ListTile(
      onTap: onTap,
      leading: payment.isCancelled
          ? CircleAvatar(
              backgroundColor: scheme.secondaryContainer,
              child: Icon(
                Icons.cancel_outlined,
                color: scheme.onSecondaryContainer,
                size: 20,
              ),
            )
          : TdayCategoryBadgeAvatar(
              tone: category?.tone ?? TdayTone.lavender,
              iconName: category?.iconName ?? 'label',
              categoryName: categoryName,
              size: 36,
            ),
      title: Text(payment.merchant),
      subtitle: Text(
        '$timeText · $statusNote',
        style: Theme.of(context).textTheme.bodySmall?.tabular,
      ),
      trailing: Text(
        formatKrw(-payment.effectiveAmount),
        style: TdayTypography.numberMedium.copyWith(
          color: payment.isCancelled ? scheme.outline : scheme.onSurface,
        ),
      ),
    );
  }
}

/// Desktop DataTable for payments with selection for bulk category edit.
class PaymentDataTable extends StatelessWidget {
  const PaymentDataTable({
    super.key,
    required this.payments,
    required this.categories,
    required this.activities,
    required this.selectedIds,
    required this.onToggleSelect,
    required this.onTapPayment,
    this.expandHeight = false,
  });

  final List<PaymentLog> payments;
  final List<Category> categories;
  final List<ActivityBlock> activities;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggleSelect;
  final ValueChanged<PaymentLog> onTapPayment;
  final bool expandHeight;

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(TdaySpace.s24),
        child: Center(child: Text('조건에 맞는 지출 내역이 없습니다.')),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final table = SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                columnSpacing: TdaySpace.s24,
                headingRowColor: WidgetStatePropertyAll(
                  Theme.of(context).colorScheme.surfaceContainerLow
                      .withValues(alpha: 0.7),
                ),
                dataRowColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return context.tdayColors.sky.withValues(alpha: 0.32);
                  }
                  return null;
                }),
                columns: const [
                  DataColumn(label: Text('일시')),
                  DataColumn(label: Text('가맹점')),
                  DataColumn(label: Text('카테고리')),
                  DataColumn(label: Text('연결된 일과')),
                  DataColumn(label: Text('상태')),
                  DataColumn(label: Text('금액'), numeric: true),
                ],
                rows: payments.map((p) {
                  final local = p.timestampUtc.toLocal();
                  final dateStr =
                      '${local.month}.${local.day} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
                  final cat = categories
                      .where((c) => c.id == p.categoryId)
                      .firstOrNull;
                  final catName = cat?.name ?? '기타';
                  final linkedActivity = p.activityBlockId == null
                      ? '—'
                      : (activities
                                .where((a) => a.id == p.activityBlockId)
                                .map((a) => a.title)
                                .firstOrNull ??
                            '—');
                  final statusStr = p.isCancelled
                      ? '취소됨 · 전액 환불'
                      : p.isRefund
                      ? '부분 환불'
                      : p.isDutchPay
                      ? '더치페이 · 내 부담'
                      : p.lowConfidenceReview
                      ? '검토 필요'
                      : '정상';
                  final isSelected = selectedIds.contains(p.id);
                  final cs = Theme.of(context).colorScheme;

                  return DataRow(
                    selected: isSelected,
                    onSelectChanged: (_) => onToggleSelect(p.id),
                    cells: [
                      DataCell(
                        Text(
                          dateStr,
                          softWrap: false,
                          style: Theme.of(context).textTheme.bodySmall?.tabular
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                        onTap: () => onTapPayment(p),
                      ),
                      DataCell(
                        Text(
                          p.merchant,
                          softWrap: false,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                decoration: p.isCancelled
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: p.isCancelled
                                    ? cs.outline
                                    : cs.onSurface,
                              ),
                        ),
                        onTap: () => onTapPayment(p),
                      ),
                      DataCell(
                        cat != null
                            ? TdayCategoryChip(category: cat)
                            : Text(catName, softWrap: false),
                        onTap: () => onTapPayment(p),
                      ),
                      DataCell(
                        Text(
                          linkedActivity,
                          softWrap: false,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: linkedActivity == '—'
                                    ? cs.outline
                                    : cs.onSurfaceVariant,
                              ),
                        ),
                        onTap: () => onTapPayment(p),
                      ),
                      DataCell(
                        _LedgerStatusPill(
                          label: statusStr,
                          isCancelled: p.isCancelled,
                          isRefund: p.isRefund,
                          isDutchPay: p.isDutchPay,
                          isReview: p.lowConfidenceReview,
                        ),
                        onTap: () => onTapPayment(p),
                      ),
                      DataCell(
                        Text(
                          p.isCancelled ? '0원' : formatKrw(-p.effectiveAmount),
                          softWrap: false,
                          style: TdayTypography.numberMedium.copyWith(
                            decoration: p.isCancelled
                                ? TextDecoration.lineThrough
                                : null,
                            color: p.isCancelled ? cs.outline : cs.onSurface,
                          ),
                        ),
                        onTap: () => onTapPayment(p),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          );
          if (!expandHeight) return table;
          return Scrollbar(child: SingleChildScrollView(child: table));
        },
      ),
    );
  }
}

/// Subscription list matching Image 8 (`media_1797946709320_a5b93803.png`):
/// 3 luminous KPI cards + 2-column monthly & yearly subscription containers.
class SubscriptionListView extends StatelessWidget {
  const SubscriptionListView({
    super.key,
    required this.subscriptions,
    required this.nowUtc,
    this.onTapSubscription,
    this.expandHeight = false,
  });

  final List<Subscription> subscriptions;
  final DateTime nowUtc;
  final ValueChanged<Subscription>? onTapSubscription;
  final bool expandHeight;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final monthlySubs = subscriptions.where((s) => !s.isYearly).toList();
    final yearlySubs = subscriptions.where((s) => s.isYearly).toList();
    final monthlyActive = monthlySubs.where((s) => s.isActive).toList();
    final yearlyActive = yearlySubs.where((s) => s.isActive).toList();

    final monthlyDirectTotal = monthlyActive.fold<int>(
      0,
      (sum, s) => sum + s.amount,
    );
    final yearlyDirectTotal = yearlyActive.fold<int>(
      0,
      (sum, s) => sum + s.amount,
    );
    final yearlyMonthlyEqTotal = yearlyActive.fold<int>(
      0,
      (sum, s) => sum + s.monthlyEquivalentAmount,
    );
    final monthlyEquivalentTotal = monthlyDirectTotal + yearlyMonthlyEqTotal;

    final kpiCards = [
      _AuroraKpiCard(
        title: '월간 구독 합계 (${monthlyActive.length}건)',
        value: '${formatKrw(monthlyDirectTotal)} / 월',
        valueColor: cs.primary,
        gradientColors: [
          tday.sky.withValues(alpha: 0.48),
          cs.surfaceContainerLowest,
        ],
        borderColor: tday.luminousBorder.withValues(alpha: 0.5),
      ),
      _AuroraKpiCard(
        title: '연간 구독 합계 (${yearlyActive.length}건 · 별도 표기)',
        value: '${formatKrw(yearlyDirectTotal)} / 년',
        suffixValue: '(월 ${formatKrw(yearlyMonthlyEqTotal)})',
        valueColor: cs.tertiary,
        gradientColors: [
          tday.lavender.withValues(alpha: 0.55),
          cs.surfaceContainerLowest,
        ],
        borderColor: cs.tertiary.withValues(alpha: 0.45),
      ),
      _AuroraKpiCard(
        title: '월 환산 총 고정 지출',
        value: '${formatKrw(monthlyEquivalentTotal)} / 월',
        valueColor: cs.onSurface,
        gradientColors: [
          tday.mint.withValues(alpha: 0.35),
          tday.sky.withValues(alpha: 0.30),
        ],
        borderColor: tday.luminousBorder.withValues(alpha: 0.45),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 760) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < kpiCards.length; i++) ...[
                      if (i > 0) const SizedBox(width: TdaySpace.s16),
                      Expanded(child: kpiCards[i]),
                    ],
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < kpiCards.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s12),
                  kpiCards[i],
                ],
              ],
            );
          },
        ),
        const SizedBox(height: TdaySpace.s16),
        if (expandHeight)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final monthlyPanel = _buildMonthlySectionCard(
                  context,
                  monthlySubs,
                  cs,
                  tt,
                  expandList: constraints.maxWidth >= 900,
                );
                final yearlyPanel = _buildYearlySectionCard(
                  context,
                  yearlySubs,
                  cs,
                  tt,
                  expandList: constraints.maxWidth >= 900,
                );
                if (constraints.maxWidth >= 900) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: monthlyPanel),
                      const SizedBox(width: TdaySpace.s16),
                      Expanded(child: yearlyPanel),
                    ],
                  );
                }
                return Scrollbar(
                  child: ListView(
                    padding: const EdgeInsets.only(
                      bottom: TdaySpace.listBottom,
                    ),
                    children: [
                      monthlyPanel,
                      const SizedBox(height: TdaySpace.s16),
                      yearlyPanel,
                    ],
                  ),
                );
              },
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final monthlyPanel = _buildMonthlySectionCard(
                context,
                monthlySubs,
                cs,
                tt,
              );
              final yearlyPanel = _buildYearlySectionCard(
                context,
                yearlySubs,
                cs,
                tt,
              );
              if (constraints.maxWidth >= 900) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: monthlyPanel),
                    const SizedBox(width: TdaySpace.s16),
                    Expanded(child: yearlyPanel),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  monthlyPanel,
                  const SizedBox(height: TdaySpace.s16),
                  yearlyPanel,
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _buildMonthlySectionCard(
    BuildContext context,
    List<Subscription> monthlySubs,
    ColorScheme cs,
    TextTheme tt, {
    bool expandList = false,
  }) {
    final list = monthlySubs.isEmpty
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: TdaySpace.s24),
            child: Center(child: Text('등록된 월간 구독이 없습니다.')),
          )
        : expandList
        ? Scrollbar(
            child: ListView.separated(
              itemCount: monthlySubs.length,
              separatorBuilder: (_, _) => const SizedBox(height: TdaySpace.s12),
              itemBuilder: (context, i) => _SubscriptionSubCard(
                sub: monthlySubs[i],
                nowUtc: nowUtc,
                isYearlyStyle: false,
                onTap: onTapSubscription == null
                    ? null
                    : () => onTapSubscription!(monthlySubs[i]),
              ),
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < monthlySubs.length; i++) ...[
                if (i > 0) const SizedBox(height: TdaySpace.s12),
                _SubscriptionSubCard(
                  sub: monthlySubs[i],
                  nowUtc: nowUtc,
                  isYearlyStyle: false,
                  onTap: onTapSubscription == null
                      ? null
                      : () => onTapSubscription!(monthlySubs[i]),
                ),
              ],
            ],
          );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '월간 구독 목록',
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: TdaySpace.s12),
          if (expandList && monthlySubs.isNotEmpty)
            Expanded(child: list)
          else
            list,
        ],
      ),
    );
  }

  Widget _buildYearlySectionCard(
    BuildContext context,
    List<Subscription> yearlySubs,
    ColorScheme cs,
    TextTheme tt, {
    bool expandList = false,
  }) {
    final list = yearlySubs.isEmpty
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: TdaySpace.s24),
            child: Center(child: Text('등록된 연간 구독이 없습니다.')),
          )
        : expandList
        ? Scrollbar(
            child: ListView.separated(
              itemCount: yearlySubs.length,
              separatorBuilder: (_, _) => const SizedBox(height: TdaySpace.s12),
              itemBuilder: (context, i) => _SubscriptionSubCard(
                sub: yearlySubs[i],
                nowUtc: nowUtc,
                isYearlyStyle: true,
                onTap: onTapSubscription == null
                    ? null
                    : () => onTapSubscription!(yearlySubs[i]),
              ),
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < yearlySubs.length; i++) ...[
                if (i > 0) const SizedBox(height: TdaySpace.s12),
                _SubscriptionSubCard(
                  sub: yearlySubs[i],
                  nowUtc: nowUtc,
                  isYearlyStyle: true,
                  onTap: onTapSubscription == null
                      ? null
                      : () => onTapSubscription!(yearlySubs[i]),
                ),
              ],
            ],
          );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(
          color: cs.tertiary.withValues(alpha: 0.45),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '연간 구독 목록 (별도 표기)',
            style: tt.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: cs.tertiary,
            ),
          ),
          const SizedBox(height: TdaySpace.s12),
          if (expandList && yearlySubs.isNotEmpty)
            Expanded(child: list)
          else
            list,
        ],
      ),
    );
  }
}

class _SubscriptionSubCard extends StatelessWidget {
  const _SubscriptionSubCard({
    required this.sub,
    required this.nowUtc,
    required this.isYearlyStyle,
    this.onTap,
  });

  final Subscription sub;
  final DateTime nowUtc;
  final bool isYearlyStyle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final nowLocal = nowUtc.toLocal();
    final nextLocal = sub.upcomingBillingDateLocal(nowLocal);
    final daysLeft = sub.daysUntilNextBilling(nowLocal);
    final dDay = !sub.isActive
        ? '일시중지'
        : daysLeft == 0
        ? 'D-Day'
        : 'D-$daysLeft';

    final subtitle = isYearlyStyle
        ? '${nextLocal.year}년 ${nextLocal.month}월 ${nextLocal.day}일 결제 예정 · 월 환산 ${formatKrw(sub.monthlyEquivalentAmount)}'
        : '매월 ${sub.billingDay}일 (다음 ${nextLocal.month}월 ${nextLocal.day}일) · $dDay';

    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s16,
            vertical: TdaySpace.s12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(TdayRadius.md),
            border: Border.all(
              color: isYearlyStyle
                  ? cs.tertiary.withValues(alpha: 0.35)
                  : cs.outlineVariant,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            sub.name,
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!sub.isActive) ...[
                          const SizedBox(width: TdaySpace.s8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(
                                TdayRadius.xs,
                              ),
                            ),
                            child: Text(
                              '일시중지',
                              style: tt.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TdaySpace.s12),
              Text(
                isYearlyStyle
                    ? '${formatKrw(sub.amount)} / 년'
                    : '${formatKrw(sub.amount)} / 월',
                style: TdayTypography.numberMedium.copyWith(
                  color: isYearlyStyle ? cs.tertiary : cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _DebtLoanFilter { all, receivable, payable }

/// Budget, debt/loan, & Dutch-pay settlement view.
class BudgetProgressListView extends StatefulWidget {
  const BudgetProgressListView({
    super.key,
    required this.store,
    required this.monthKey,
    this.onTapCategoryBudget,
    this.onTapAddDebtLoan,
    this.onTapEditDebtLoan,
    this.expandHeight = false,
  });

  final TdayStore store;
  final String monthKey;
  final ValueChanged<String>? onTapCategoryBudget;
  final VoidCallback? onTapAddDebtLoan;
  final ValueChanged<DebtLoanRecord>? onTapEditDebtLoan;
  final bool expandHeight;

  @override
  State<BudgetProgressListView> createState() => _BudgetProgressListViewState();
}

class _BudgetProgressListViewState extends State<BudgetProgressListView> {
  _DebtLoanFilter _filter = _DebtLoanFilter.all;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final store = widget.store;
    final monthKey = widget.monthKey;
    final monthNum = int.tryParse(monthKey.split('-').last) ?? 12;

    final totalProgress = store.monthlyTotalBudgetProgress(monthKey);
    final totalLimit = totalProgress.limit;
    final totalSpent = totalProgress.spent;
    final totalPct = totalLimit > 0 ? (totalProgress.ratio * 100).round() : 0;
    final remaining = totalLimit - totalSpent;

    final dutchPayments =
        store.payments.where((p) => !p.isDeleted && p.isDutchPay).toList()
          ..sort((a, b) => b.timestampUtc.compareTo(a.timestampUtc));
    final unsettledDutch = dutchPayments
        .where((p) => !p.isDutchSettled)
        .toList();
    final unsettledDutchReceivable = unsettledDutch.fold<int>(
      0,
      (sum, p) =>
          sum +
          math.max(0, (p.originalTotalAmount ?? p.amount) - p.effectiveAmount),
    );

    final allDebtLoans = List<DebtLoanRecord>.from(store.debtLoans)
      ..sort((a, b) {
        if (a.isSettled != b.isSettled) return a.isSettled ? 1 : -1;
        final aDue = a.dueDateUtc ?? a.createdAtUtc;
        final bDue = b.dueDateUtc ?? b.createdAtUtc;
        return aDue.compareTo(bDue);
      });

    final unsettledReceivables = allDebtLoans
        .where((d) => d.isReceivable && !d.isSettled)
        .toList();
    final unsettledPayables = allDebtLoans
        .where((d) => d.isPayable && !d.isSettled)
        .toList();

    final unsettledReceivableTotal =
        unsettledDutchReceivable +
        unsettledReceivables.fold<int>(0, (sum, d) => sum + d.amount);
    final unsettledReceivableCount =
        unsettledDutch.length + unsettledReceivables.length;
    final unsettledPayableTotal = unsettledPayables.fold<int>(
      0,
      (sum, d) => sum + d.amount,
    );

    final filteredDebtLoans = switch (_filter) {
      _DebtLoanFilter.all => allDebtLoans,
      _DebtLoanFilter.receivable =>
        allDebtLoans.where((d) => d.isReceivable).toList(),
      _DebtLoanFilter.payable =>
        allDebtLoans.where((d) => d.isPayable).toList(),
    };
    final visibleDutchPayments = _filter == _DebtLoanFilter.payable
        ? const <PaymentLog>[]
        : dutchPayments;

    final expenseCats = store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .where((c) {
          final p = store.budgetProgress(c.id, monthKey);
          return p.limit > 0 || p.spent > 0;
        })
        .toList();

    final kpiCards = [
      _AuroraKpiCard(
        title: '$monthNum월 목표 예산',
        value: totalLimit > 0 ? formatKrw(totalLimit) : '미설정',
        subtitle: totalLimit > 0
            ? '잔여 ${formatKrw(remaining)} · ${remaining >= 0 ? '안정' : '초과'}'
            : '상단 버튼으로 목표 예산을 설정하세요',
        valueColor: cs.primary,
        gradientColors: [
          tday.sky.withValues(alpha: 0.45),
          cs.surfaceContainerLowest,
        ],
        borderColor: tday.luminousBorder.withValues(alpha: 0.5),
      ),
      _AuroraKpiCard(
        title: totalLimit > 0 ? '현재 누적 지출 ($totalPct%)' : '현재 누적 지출',
        value: formatKrw(totalSpent),
        subtitle: totalLimit > 0 ? '목표 예산의 $totalPct% 집행' : '이번 달 누적 지출 합계',
        valueColor: cs.onSurface,
        gradientColors: [cs.surfaceContainerLow, cs.surfaceContainerLowest],
        borderColor: cs.outlineVariant,
      ),
      _AuroraKpiCard(
        title: '받을 돈 미정산 ($unsettledReceivableCount건)',
        value: formatKrw(unsettledReceivableTotal),
        subtitle: unsettledReceivableCount == 0
            ? '미정산 항목 없음'
            : '더치페이 · 빌려준 돈 포함',
        valueColor: cs.tertiary,
        gradientColors: [
          tday.lavender.withValues(alpha: 0.55),
          cs.surfaceContainerLowest,
        ],
        borderColor: cs.tertiary.withValues(alpha: 0.45),
      ),
      _AuroraKpiCard(
        title: '갚을 돈 미정산 (${unsettledPayables.length}건)',
        value: formatKrw(unsettledPayableTotal),
        subtitle: unsettledPayables.isEmpty ? '미정산 항목 없음' : '빌린 돈 · 상환 예정',
        valueColor: cs.error,
        gradientColors: [
          cs.errorContainer.withValues(alpha: 0.38),
          cs.surfaceContainerLowest,
        ],
        borderColor: cs.error.withValues(alpha: 0.35),
      ),
    ];

    Widget buildCategoryPanel({bool expandList = false}) {
      final list = expenseCats.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: TdaySpace.s24),
              child: Center(child: Text('설정된 카테고리 예산이 없습니다.')),
            )
          : expandList
          ? Scrollbar(
              child: ListView.separated(
                itemCount: expenseCats.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: TdaySpace.s12),
                itemBuilder: (context, i) => _BudgetSubCard(
                  category: expenseCats[i],
                  progress: store.budgetProgress(expenseCats[i].id, monthKey),
                  onTap: widget.onTapCategoryBudget == null
                      ? null
                      : () => widget.onTapCategoryBudget!(expenseCats[i].id),
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < expenseCats.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s12),
                  _BudgetSubCard(
                    category: expenseCats[i],
                    progress: store.budgetProgress(expenseCats[i].id, monthKey),
                    onTap: widget.onTapCategoryBudget == null
                        ? null
                        : () => widget.onTapCategoryBudget!(expenseCats[i].id),
                  ),
                ],
              ],
            );

      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(TdayRadius.lg),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '카테고리별 월 예산 집행 현황',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: TdaySpace.s12),
            if (expandList && expenseCats.isNotEmpty)
              Expanded(child: list)
            else
              list,
          ],
        ),
      );
    }

    Widget buildSettlementPanel({bool expandList = false}) {
      final hasItems =
          filteredDebtLoans.isNotEmpty || visibleDutchPayments.isNotEmpty;
      final itemCount = filteredDebtLoans.length + visibleDutchPayments.length;

      Widget buildItemAt(int index) {
        if (index < filteredDebtLoans.length) {
          final record = filteredDebtLoans[index];
          return _DebtLoanSubCard(
            record: record,
            onToggleSettled: () => store.toggleDebtLoanSettled(record.id),
            onTapEdit: widget.onTapEditDebtLoan == null
                ? null
                : () => widget.onTapEditDebtLoan!(record),
          );
        }
        final payment = visibleDutchPayments[index - filteredDebtLoans.length];
        return _DutchPaySubCard(
          payment: payment,
          onToggleSettled: () {
            store.upsertPayment(
              payment.copyWith(isDutchSettled: !payment.isDutchSettled),
            );
          },
        );
      }

      final list = !hasItems
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: TdaySpace.s24),
              child: Center(
                child: Text(
                  '등록된 받을 돈·갚을 돈이나 더치페이 내역이 없습니다.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : expandList
          ? Scrollbar(
              child: ListView.separated(
                itemCount: itemCount,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: TdaySpace.s12),
                itemBuilder: (context, i) => buildItemAt(i),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < itemCount; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s12),
                  buildItemAt(i),
                ],
              ],
            );

      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(TdayRadius.lg),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '더치페이 · 공동 지출 정산 내역',
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '받을 돈 · 갚을 돈 및 더치페이 정산 관리',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                if (widget.onTapAddDebtLoan != null)
                  OutlinedButton.icon(
                    key: const ValueKey('debt_loan_panel_add_btn'),
                    onPressed: widget.onTapAddDebtLoan,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('내역 추가'),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: TdaySpace.s12,
                        vertical: TdaySpace.s8,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              children: [
                ChoiceChip(
                  key: const ValueKey('debt_filter_all'),
                  label: const Text('전체'),
                  selected: _filter == _DebtLoanFilter.all,
                  onSelected: (_) =>
                      setState(() => _filter = _DebtLoanFilter.all),
                ),
                ChoiceChip(
                  key: const ValueKey('debt_filter_receivable'),
                  label: const Text('받을 돈'),
                  selected: _filter == _DebtLoanFilter.receivable,
                  onSelected: (_) =>
                      setState(() => _filter = _DebtLoanFilter.receivable),
                ),
                ChoiceChip(
                  key: const ValueKey('debt_filter_payable'),
                  label: const Text('갚을 돈'),
                  selected: _filter == _DebtLoanFilter.payable,
                  onSelected: (_) =>
                      setState(() => _filter = _DebtLoanFilter.payable),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            if (expandList && hasItems) Expanded(child: list) else list,
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 1120) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < kpiCards.length; i++) ...[
                      if (i > 0) const SizedBox(width: TdaySpace.s16),
                      Expanded(child: kpiCards[i]),
                    ],
                  ],
                ),
              );
            }
            if (constraints.maxWidth >= 560) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: kpiCards[0]),
                        const SizedBox(width: TdaySpace.s12),
                        Expanded(child: kpiCards[1]),
                      ],
                    ),
                  ),
                  const SizedBox(height: TdaySpace.s12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: kpiCards[2]),
                        const SizedBox(width: TdaySpace.s12),
                        Expanded(child: kpiCards[3]),
                      ],
                    ),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < kpiCards.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s12),
                  kpiCards[i],
                ],
              ],
            );
          },
        ),
        const SizedBox(height: TdaySpace.s16),
        if (widget.expandHeight)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 960) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: buildCategoryPanel(expandList: true)),
                      const SizedBox(width: TdaySpace.s16),
                      Expanded(child: buildSettlementPanel(expandList: true)),
                    ],
                  );
                }
                return Scrollbar(
                  child: ListView(
                    padding: const EdgeInsets.only(
                      bottom: TdaySpace.listBottom,
                    ),
                    children: [
                      buildCategoryPanel(),
                      const SizedBox(height: TdaySpace.s16),
                      buildSettlementPanel(),
                    ],
                  ),
                );
              },
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 960) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: buildCategoryPanel()),
                    const SizedBox(width: TdaySpace.s16),
                    Expanded(child: buildSettlementPanel()),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  buildCategoryPanel(),
                  const SizedBox(height: TdaySpace.s16),
                  buildSettlementPanel(),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _AuroraKpiCard extends StatelessWidget {
  const _AuroraKpiCard({
    required this.title,
    required this.value,
    required this.valueColor,
    required this.gradientColors,
    required this.borderColor,
    this.suffixValue,
    this.subtitle,
  });

  final String title;
  final String value;
  final String? suffixValue;
  final String? subtitle;
  final Color valueColor;
  final List<Color> gradientColors;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: TdaySpace.s8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: TdayTypography.numberLarge.copyWith(color: valueColor),
                ),
                if (suffixValue != null) ...[
                  const SizedBox(width: TdaySpace.s8),
                  Text(
                    suffixValue!,
                    style: tt.bodyMedium?.tabular.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: TdaySpace.s4),
            Text(
              subtitle!,
              style: tt.bodySmall?.tabular.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _BudgetSubCard extends StatelessWidget {
  const _BudgetSubCard({
    required this.category,
    required this.progress,
    this.onTap,
  });

  final Category category;
  final BudgetProgress progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final hasLimit = progress.limit > 0;
    final ratio = hasLimit ? progress.ratio : 0.0;
    final pct = (ratio * 100).round();
    final barColor = !hasLimit
        ? cs.outline
        : ratio >= 1.0
        ? cs.error
        : ratio >= 0.8
        ? tday.warning
        : (category.tone == TdayTone.lavender ? cs.tertiary : cs.primary);

    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Container(
          padding: const EdgeInsets.all(TdaySpace.s16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(TdayRadius.md),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    category.name,
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    hasLimit
                        ? '${formatKrw(progress.spent)} / ${formatKrw(progress.limit)} ($pct%)'
                        : '${formatKrw(progress.spent)} / 미설정',
                    style: tt.bodySmall?.tabular.copyWith(
                      color: ratio >= 0.8 && hasLimit
                          ? barColor
                          : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(TdayRadius.full),
                  child: LinearProgressIndicator(
                    value: hasLimit ? ratio.clamp(0.0, 1.0) : 0.0,
                    minHeight: 8,
                    color: barColor,
                    backgroundColor: cs.surfaceContainerHighest,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DebtLoanSubCard extends StatelessWidget {
  const _DebtLoanSubCard({
    required this.record,
    required this.onToggleSettled,
    this.onTapEdit,
  });

  final DebtLoanRecord record;
  final VoidCallback onToggleSettled;
  final VoidCallback? onTapEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final badgeBg = record.isReceivable
        ? tday.lavender
        : cs.errorContainer.withValues(alpha: 0.75);
    final badgeFg = record.isReceivable ? tday.onPastel : cs.onErrorContainer;
    final badgeLabel = record.isReceivable ? '받을 돈' : '갚을 돈';
    final dueLocal = record.dueDateUtc?.toLocal();
    final dueText = dueLocal == null
        ? null
        : '${dueLocal.year}.${dueLocal.month.toString().padLeft(2, '0')}.${dueLocal.day.toString().padLeft(2, '0')} 마감';

    final badge = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: badgeBg,
        borderRadius: BorderRadius.circular(TdayRadius.full),
      ),
      child: Text(
        badgeLabel,
        style: tt.labelSmall?.copyWith(
          color: badgeFg,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    final metaWrap = Wrap(
      spacing: TdaySpace.s8,
      runSpacing: 4,
      children: [
        if (dueText != null)
          Text(
            dueText,
            style: tt.bodySmall?.tabular.copyWith(color: cs.onSurfaceVariant),
          ),
        if (record.linkedTodoId != null)
          Text(
            '· 할 일 연동',
            style: tt.bodySmall?.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        if (record.isPayable && record.recordAsExpenseWhenSettled)
          Text(
            '· 완료 시 지출 기록',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        if (record.memo != null && record.memo!.isNotEmpty)
          Text(
            '· ${record.memo}',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
      ],
    );

    final actionButton = record.isSettled
        ? InkWell(
            onTap: onToggleSettled,
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s12,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: tday.mint,
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
              child: Text(
                '완료됨',
                style: tt.labelMedium?.copyWith(
                  color: tday.onPastel,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
        : FilledButton(
            onPressed: onToggleSettled,
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s16,
                vertical: TdaySpace.s8,
              ),
            ),
            child: const Text('정산 완료'),
          );

    return InkWell(
      onTap: onTapEdit,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: Container(
        padding: const EdgeInsets.all(TdaySpace.s16),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(TdayRadius.md),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 440;
            final titleStyle = tt.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              decoration: record.isSettled ? TextDecoration.lineThrough : null,
              color: record.isSettled ? cs.onSurfaceVariant : cs.onSurface,
            );
            final amountText = Text(
              formatKrw(record.amount),
              style: tt.titleMedium?.tabular.copyWith(
                fontWeight: FontWeight.w800,
                color: record.isSettled
                    ? cs.onSurfaceVariant
                    : (record.isReceivable ? cs.primary : cs.error),
              ),
            );

            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      badge,
                      const SizedBox(width: TdaySpace.s8),
                      Expanded(
                        child: Text(
                          '${record.counterparty} · ${record.title}',
                          style: titleStyle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (dueText != null ||
                      record.linkedTodoId != null ||
                      (record.isPayable && record.recordAsExpenseWhenSettled) ||
                      (record.memo != null && record.memo!.isNotEmpty)) ...[
                    const SizedBox(height: TdaySpace.s8),
                    metaWrap,
                  ],
                  const SizedBox(height: TdaySpace.s12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [amountText, actionButton],
                  ),
                ],
              );
            }

            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          badge,
                          const SizedBox(width: TdaySpace.s8),
                          Expanded(
                            child: Text(
                              '${record.counterparty} · ${record.title}',
                              style: titleStyle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      if (dueText != null ||
                          record.linkedTodoId != null ||
                          (record.isPayable &&
                              record.recordAsExpenseWhenSettled) ||
                          (record.memo != null && record.memo!.isNotEmpty)) ...[
                        const SizedBox(height: 6),
                        metaWrap,
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: TdaySpace.s12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    amountText,
                    const SizedBox(height: TdaySpace.s8),
                    actionButton,
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DutchPaySubCard extends StatelessWidget {
  const _DutchPaySubCard({
    required this.payment,
    required this.onToggleSettled,
  });

  final PaymentLog payment;
  final VoidCallback onToggleSettled;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final total = payment.originalTotalAmount ?? payment.amount;
    final myShare = payment.effectiveAmount;
    final receivable = math.max(0, total - myShare);

    final badge = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: tday.sky,
        borderRadius: BorderRadius.circular(TdayRadius.full),
      ),
      child: Text(
        '더치페이',
        style: tt.labelSmall?.copyWith(
          color: cs.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    final actionButton = payment.isDutchSettled
        ? InkWell(
            onTap: onToggleSettled,
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s12,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: tday.mint,
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
              child: Text(
                '완료됨',
                style: tt.labelMedium?.copyWith(
                  color: tday.onPastel,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
        : FilledButton(
            onPressed: onToggleSettled,
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s16,
                vertical: TdaySpace.s8,
              ),
            ),
            child: const Text('정산 완료'),
          );

    return Container(
      padding: const EdgeInsets.all(TdaySpace.s16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 440;
          final titleWidget = Text(
            '${payment.merchant} (총 ${formatKrw(total)})',
            style: tt.titleSmall?.tabular.copyWith(fontWeight: FontWeight.w700),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          );
          final subtitleWidget = Text(
            '내 부담 ${formatKrw(myShare)} · 받을 금액 ${formatKrw(receivable)}',
            style: tt.bodySmall?.tabular.copyWith(color: cs.onSurfaceVariant),
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    badge,
                    const SizedBox(width: TdaySpace.s8),
                    Expanded(child: titleWidget),
                  ],
                ),
                const SizedBox(height: TdaySpace.s8),
                subtitleWidget,
                const SizedBox(height: TdaySpace.s12),
                Align(alignment: Alignment.centerRight, child: actionButton),
              ],
            );
          }

          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        badge,
                        const SizedBox(width: TdaySpace.s8),
                        Expanded(child: titleWidget),
                      ],
                    ),
                    const SizedBox(height: 6),
                    subtitleWidget,
                  ],
                ),
              ),
              const SizedBox(width: TdaySpace.s12),
              actionButton,
            ],
          );
        },
      ),
    );
  }
}

/// 3-KPI card row for Desktop Ledger Expense tab (`16:262`).
class DesktopLedgerKpiRow extends StatelessWidget {
  const DesktopLedgerKpiRow({
    super.key,
    required this.monthLabel,
    required this.spentAmount,
    required this.budgetLimit,
    required this.subscriptions,
    required this.nowUtc,
  });

  final String monthLabel;
  final int spentAmount;
  final int budgetLimit;
  final List<Subscription> subscriptions;
  final DateTime nowUtc;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final nowLocal = nowUtc.toLocal();
    final activeSubs = subscriptions.where((s) => s.isActive).toList()
      ..sort(
        (a, b) => a
            .upcomingBillingDateLocal(nowLocal)
            .compareTo(b.upcomingBillingDateLocal(nowLocal)),
      );
    final monthlyEq = activeSubs.fold<int>(
      0,
      (sum, s) => sum + s.monthlyEquivalentAmount,
    );
    final nextDays = activeSubs.isEmpty
        ? null
        : activeSubs.first.daysUntilNextBilling(nowLocal);
    final remaining = budgetLimit > 0 ? budgetLimit - spentAmount : 0;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LedgerBudgetSummaryCard(
              monthLabel: monthLabel,
              spentAmount: spentAmount,
              budgetLimit: budgetLimit,
            ),
          ),
          const SizedBox(width: TdaySpace.s16),
          Expanded(
            child: Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.lg),
                side: BorderSide(
                  color: context.tdayColors.luminousBorder.withValues(
                    alpha: 0.45,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(TdaySpace.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '구독 · 고정비 (월 환산)',
                      style: tt.labelLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      formatKrw(monthlyEq),
                      style: TdayTypography.numberLarge,
                    ),
                    Text(
                      activeSubs.isEmpty
                          ? '활성 구독 없음'
                          : '${activeSubs.length}건 · 다음 결제 ${nextDays == 0 ? '오늘' : 'D-$nextDays'}',
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: TdaySpace.s16),
          Expanded(
            child: Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.lg),
                side: BorderSide(
                  color: context.tdayColors.luminousBorder.withValues(
                    alpha: 0.45,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(TdaySpace.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '남은 예산',
                      style: tt.labelLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      budgetLimit <= 0 ? '미설정' : formatKrw(remaining),
                      style: TdayTypography.numberLarge.copyWith(
                        color: remaining < 0 ? cs.error : cs.onSurface,
                      ),
                    ),
                    Text(
                      budgetLimit <= 0
                          ? '정산·예산 탭에서 설정'
                          : (remaining >= 0 ? '예산 여유 있음' : '예산 초과 주의'),
                      style: tt.bodySmall?.copyWith(
                        color: remaining < 0 ? cs.error : cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerStatusPill extends StatelessWidget {
  const _LedgerStatusPill({
    required this.label,
    required this.isCancelled,
    required this.isRefund,
    required this.isDutchPay,
    this.isReview = false,
  });

  final String label;
  final bool isCancelled;
  final bool isRefund;
  final bool isDutchPay;
  final bool isReview;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tday = context.tdayColors;
    final bg = isCancelled
        ? cs.surfaceContainerHigh
        : isRefund
        ? cs.errorContainer
        : isDutchPay
        ? tday.sky
        : isReview
        ? tday.lavender
        : tday.mint;
    final fg = isCancelled
        ? cs.onSurfaceVariant
        : isRefund
        ? cs.onErrorContainer
        : isDutchPay
        ? cs.primary
        : tday.onPastel;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TdayRadius.xs),
      ),
      child: Text(
        label,
        softWrap: false,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: fg, fontWeight: FontWeight.w700),
      ),
    );
  }
}
