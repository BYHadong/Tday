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
              Icon(Icons.chevron_right, color: scheme.onTertiaryContainer),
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
  });

  final List<PaymentLog> payments;
  final List<Category> categories;
  final ValueChanged<PaymentLog> onTapPayment;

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

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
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
  });

  final List<PaymentLog> payments;
  final List<Category> categories;
  final List<ActivityBlock> activities;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggleSelect;
  final ValueChanged<PaymentLog> onTapPayment;

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(TdaySpace.s24),
        child: Center(child: Text('조건에 맞는 지출 내역이 없습니다.')),
      );
    }

    return Card(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              columnSpacing: TdaySpace.s24,
              columns: const [
                DataColumn(label: Text('일시')),
                DataColumn(label: Text('가맹점')),
                DataColumn(label: Text('카테고리')),
                DataColumn(label: Text('연결 일과')),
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
                    ? '-'
                    : (activities
                              .where((a) => a.id == p.activityBlockId)
                              .map((a) => a.title)
                              .firstOrNull ??
                          '-');
                final statusStr = p.isCancelled
                    ? '취소됨'
                    : p.isRefund
                    ? '환불'
                    : p.isDutchPay
                    ? '더치페이'
                    : '정상';

                return DataRow(
                  selected: selectedIds.contains(p.id),
                  onSelectChanged: (_) => onToggleSelect(p.id),
                  cells: [
                    DataCell(
                      Text(
                        dateStr,
                        softWrap: false,
                        style: Theme.of(context).textTheme.bodySmall?.tabular,
                      ),
                      onTap: () => onTapPayment(p),
                    ),
                    DataCell(
                      Text(p.merchant, softWrap: false),
                      onTap: () => onTapPayment(p),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TdayCategoryIcon(
                            iconName: cat?.iconName ?? 'label',
                            categoryName: catName,
                            size: 16,
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          Text(catName, softWrap: false),
                        ],
                      ),
                      onTap: () => onTapPayment(p),
                    ),
                    DataCell(
                      Text(linkedActivity, softWrap: false),
                      onTap: () => onTapPayment(p),
                    ),
                    DataCell(
                      Text(statusStr, softWrap: false),
                      onTap: () => onTapPayment(p),
                    ),
                    DataCell(
                      Text(
                        formatKrw(-p.effectiveAmount),
                        softWrap: false,
                        style: TdayTypography.numberMedium,
                      ),
                      onTap: () => onTapPayment(p),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Subscription list with monthly-equivalent banner and D-day reminders.
class SubscriptionListView extends StatelessWidget {
  const SubscriptionListView({
    super.key,
    required this.subscriptions,
    required this.nowUtc,
    this.onAddSubscription,
    this.onTapSubscription,
  });

  final List<Subscription> subscriptions;
  final DateTime nowUtc;
  final VoidCallback? onAddSubscription;
  final ValueChanged<Subscription>? onTapSubscription;

  @override
  Widget build(BuildContext context) {
    final activeSubs = subscriptions.where((s) => s.isActive).toList();
    final monthlyTotal = activeSubs.fold<int>(0, (sum, s) => sum + s.amount);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '월 환산 구독·고정비',
                        style: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(color: scheme.onPrimaryContainer),
                      ),
                      const SizedBox(height: TdaySpace.s4),
                      Text(
                        formatKrw(monthlyTotal),
                        style: TdayTypography.numberLarge.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onAddSubscription != null)
                  FilledButton.tonalIcon(
                    onPressed: onAddSubscription,
                    icon: const Icon(Icons.add),
                    label: const Text('구독 추가'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        if (subscriptions.isEmpty)
          const Padding(
            padding: EdgeInsets.all(TdaySpace.s24),
            child: Center(child: Text('등록된 구독이 없습니다.')),
          )
        else
          Card(
            child: Column(
              children: [
                for (var i = 0; i < subscriptions.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _SubscriptionTile(
                    sub: subscriptions[i],
                    nowUtc: nowUtc,
                    onTap: onTapSubscription == null
                        ? null
                        : () => onTapSubscription!(subscriptions[i]),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({
    required this.sub,
    required this.nowUtc,
    this.onTap,
  });

  final Subscription sub;
  final DateTime nowUtc;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final daysLeft = sub.nextBillingDateUtc.difference(nowUtc).inDays;
    final dDay = daysLeft <= 0 ? 'D-Day' : 'D-$daysLeft';

    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        child: Text(
          dDay,
          style: Theme.of(context).textTheme.labelSmall?.tabular,
        ),
      ),
      title: Text(sub.name),
      subtitle: Text(
        '매월 ${sub.billingDay}일 결제 예정',
        style: Theme.of(context).textTheme.bodySmall?.tabular,
      ),
      trailing: Text(formatKrw(sub.amount), style: TdayTypography.numberMedium),
    );
  }
}

/// Category budget progress bars (80% warning / 100% error).
class BudgetProgressListView extends StatelessWidget {
  const BudgetProgressListView({
    super.key,
    required this.store,
    required this.monthKey,
    this.onEditBudget,
  });

  final TdayStore store;
  final String monthKey;
  final VoidCallback? onEditBudget;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final expenseCats = store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .where((c) {
          final p = store.budgetProgress(c.id, monthKey);
          return p.limit > 0 || p.spent > 0;
        })
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '카테고리별 예산',
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onEditBudget != null)
                  TextButton.icon(
                    onPressed: onEditBudget,
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Text('+ 예산 설정 / 수정'),
                  ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            for (final cat in expenseCats) ...[
              _BudgetRow(
                category: cat,
                progress: store.budgetProgress(cat.id, monthKey),
                scheme: scheme,
              ),
              const SizedBox(height: TdaySpace.s12),
            ],
          ],
        ),
      ),
    );
  }
}

class _BudgetRow extends StatelessWidget {
  const _BudgetRow({
    required this.category,
    required this.progress,
    required this.scheme,
  });

  final Category category;
  final BudgetProgress progress;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final hasLimit = progress.limit > 0;
    final ratio = hasLimit ? progress.ratio : 0.0;
    final barColor = !hasLimit
        ? scheme.onSurfaceVariant
        : ratio >= 1.0
        ? scheme.error
        : ratio >= 0.8
        ? scheme.tertiary
        : scheme.primary;
    final statusText = !hasLimit
        ? '예산 미설정'
        : ratio >= 1.0
        ? '초과'
        : ratio >= 0.8
        ? '주의'
        : '양호';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            TdayCategoryBadgeAvatar(
              tone: category.tone,
              iconName: category.iconName,
              categoryName: category.name,
              size: 24,
            ),
            const SizedBox(width: TdaySpace.s8),
            Text(category.name, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(width: TdaySpace.s8),
            Text(
              statusText,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: barColor),
            ),
            const Spacer(),
            Text(
              hasLimit
                  ? '${formatKrw(progress.spent)} / ${formatKrw(progress.limit)}'
                  : '${formatKrw(progress.spent)} / 미설정',
              style: Theme.of(context).textTheme.bodySmall?.tabular,
            ),
          ],
        ),
        const SizedBox(height: TdaySpace.s4),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: LinearProgressIndicator(
              value: hasLimit ? ratio.clamp(0.0, 1.0) : 0.0,
              minHeight: 8,
              color: barColor,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
        ),
      ],
    );
  }
}
