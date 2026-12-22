import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'ledger_dialogs.dart';
import 'ledger_widgets.dart';

enum LedgerSegment { expenses, subscriptions, budgets }

/// SCR-005: 가계부 & 구독/고정비 관리 (Mobile + PC).
class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key, this.clock});
  final Clock? clock;

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  LedgerSegment _segment = LedgerSegment.expenses;
  String _searchQuery = '';
  String _selectedCategoryId = 'all';
  String _statusFilter = 'all'; // all | normal | dutch | cancelled | review
  bool _monthOnlyFilter = false;
  final Set<String> _selectedIds = {};

  DateTime get _nowUtc => (widget.clock ?? defaultClock)();

  String get _monthKey {
    final local = _nowUtc.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}';
  }

  List<PaymentLog> _filteredPayments() {
    final q = _searchQuery.trim().toLowerCase();
    final nowLocal = _nowUtc.toLocal();
    return _store.payments.where((p) {
      if (_monthOnlyFilter) {
        final local = p.timestampUtc.toLocal();
        if (local.year != nowLocal.year || local.month != nowLocal.month) {
          return false;
        }
      }
      if (q.isNotEmpty &&
          !p.merchant.toLowerCase().contains(q) &&
          !p.memo.toLowerCase().contains(q)) {
        return false;
      }
      if (_selectedCategoryId != 'all' && p.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_statusFilter == 'normal' && (p.isCancelled || p.isRefund)) {
        return false;
      }
      if (_statusFilter == 'dutch' && !p.isDutchPay) {
        return false;
      }
      if (_statusFilter == 'cancelled' && !p.isCancelled && !p.isRefund) {
        return false;
      }
      if (_statusFilter == 'review' && !p.lowConfidenceReview) {
        return false;
      }
      return true;
    }).toList();
  }

  void _openReviewDialog(List<PaymentLog> items) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => LowConfidenceReviewDialog(store: _store, items: items),
    );
  }

  void _openEditDialog(PaymentLog payment) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => PaymentEditDialog(store: _store, payment: payment),
    );
  }

  void _openCsvUpload() {
    showTdayAuthoringModal<int>(
      context: context,
      builder: (_) => CsvStatementUploadDialog(store: _store),
    );
  }

  void _openSubscriptionDialog([
    Subscription? sub,
    SubscriptionBillingCycle initialCycle = SubscriptionBillingCycle.monthly,
  ]) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => SubscriptionEditDialog(
        store: _store,
        subscription: sub,
        initialCycle: initialCycle,
      ),
    );
  }

  void _openBudgetDialog([String? initialCategoryId]) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => BudgetEditDialog(
        store: _store,
        monthKey: _monthKey,
        initialCategoryId: initialCategoryId,
      ),
    );
  }

  void _openAddExpenseDialog() {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => ManualExpenseAddDialog(store: _store),
    );
  }

  void _bulkDeleteSelected() {
    final count = _selectedIds.length;
    if (count == 0) return;
    for (final id in _selectedIds) {
      _store.deletePayment(id);
    }
    setState(() => _selectedIds.clear());
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text('선택한 지출 $count건을 삭제했습니다.')));
  }

  void _bulkChangeCategory(String categoryId) {
    for (final id in _selectedIds) {
      final p = _store.payments.where((e) => e.id == id).firstOrNull;
      if (p != null) {
        _store.upsertPayment(
          p.copyWith(
            categoryId: categoryId,
            sourceVersion: SourceVersion.userEdited,
          ),
        );
      }
    }
    setState(() => _selectedIds.clear());
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        return TdayStateView(
          mode: ref.watch(uiStateModeProvider),
          emptyTitle: '가계부 내역이 없습니다',
          emptySubtitle: '결제 알림이나 명세서 CSV로 지출을 기록해보세요.',
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isDesktop = width >= 1024;
              final isMobile = width < 600;
              return _buildBody(
                context,
                isDesktop: isDesktop,
                isMobile: isMobile,
                maxHeight: constraints.maxHeight,
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required bool isDesktop,
    required bool isMobile,
    required double maxHeight,
  }) {
    final payments = _filteredPayments();
    final lowConfidence = _store.payments
        .where((p) => p.lowConfidenceReview)
        .toList();
    final duplicateGroups = _store.findDuplicatePayments();
    final totalProgress = _store.monthlyTotalBudgetProgress(_monthKey);
    final pad = isMobile ? TdaySpace.s16 : TdaySpace.s24;
    final useInnerScroll = maxHeight.isFinite && maxHeight >= 500;

    final topHeaders = <Widget>[
      if (!TdayDesktopShellScope.isActive(context) || !isDesktop) ...[
        _buildMobileTitleRow(context, isMobile: isMobile),
        const SizedBox(height: TdaySpace.s12),
      ],
      _buildTopControlBar(context),
      const SizedBox(height: TdaySpace.s16),
    ];

    if (useInnerScroll) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          pad,
          pad,
          pad,
          isDesktop ? 20.0 : TdaySpace.s8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...topHeaders,
            if (_segment == LedgerSegment.expenses) ...[
              if (isDesktop)
                DesktopLedgerKpiRow(
                  monthLabel: '${_nowUtc.toLocal().month}월',
                  spentAmount: totalProgress.spent,
                  budgetLimit: totalProgress.limit,
                  subscriptions: _store.subscriptions,
                  nowUtc: _nowUtc,
                )
              else
                LedgerBudgetSummaryCard(
                  monthLabel: '${_nowUtc.toLocal().month}월',
                  spentAmount: totalProgress.spent,
                  budgetLimit: totalProgress.limit,
                ),
              const SizedBox(height: TdaySpace.s12),
              _buildFilterBar(context, isDesktop: isDesktop),
              if (duplicateGroups.isNotEmpty) ...[
                const SizedBox(height: TdaySpace.s12),
                DuplicatePaymentBanner(
                  groupCount: duplicateGroups.length,
                  onTap: () => showTdayAuthoringModal<void>(
                    context: context,
                    builder: (_) => DuplicatePaymentMergeDialog(
                      store: _store,
                      groups: duplicateGroups,
                    ),
                  ),
                ),
              ],
              if (lowConfidence.isNotEmpty) ...[
                const SizedBox(height: TdaySpace.s12),
                LowConfidenceReviewBanner(
                  count: lowConfidence.length,
                  onTap: () => _openReviewDialog(lowConfidence),
                ),
              ],
              const SizedBox(height: TdaySpace.s12),
              Expanded(
                child: isDesktop
                    ? PaymentDataTable(
                        payments: payments,
                        categories: _store.categories,
                        activities: _store.activities,
                        selectedIds: _selectedIds,
                        expandHeight: true,
                        onToggleSelect: (id) {
                          setState(() {
                            if (!_selectedIds.remove(id)) _selectedIds.add(id);
                          });
                        },
                        onTapPayment: _openEditDialog,
                      )
                    : PaymentDateGroupList(
                        payments: payments,
                        categories: _store.categories,
                        scrollable: true,
                        onTapPayment: _openEditDialog,
                      ),
              ),
            ] else if (_segment == LedgerSegment.subscriptions) ...[
              Expanded(
                child: SubscriptionListView(
                  subscriptions: _store.subscriptions,
                  nowUtc: _nowUtc,
                  expandHeight: true,
                  onTapSubscription: _openSubscriptionDialog,
                ),
              ),
            ] else ...[
              Expanded(
                child: BudgetProgressListView(
                  store: _store,
                  monthKey: _monthKey,
                  expandHeight: true,
                  onTapCategoryBudget: _openBudgetDialog,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, pad, pad, TdaySpace.listBottom),
      children: [
        ...topHeaders,
        if (_segment == LedgerSegment.expenses) ...[
          if (isDesktop)
            DesktopLedgerKpiRow(
              monthLabel: '${_nowUtc.toLocal().month}월',
              spentAmount: totalProgress.spent,
              budgetLimit: totalProgress.limit,
              subscriptions: _store.subscriptions,
              nowUtc: _nowUtc,
            )
          else
            LedgerBudgetSummaryCard(
              monthLabel: '${_nowUtc.toLocal().month}월',
              spentAmount: totalProgress.spent,
              budgetLimit: totalProgress.limit,
            ),
          const SizedBox(height: TdaySpace.s12),
          _buildFilterBar(context, isDesktop: isDesktop),
          if (duplicateGroups.isNotEmpty) ...[
            const SizedBox(height: TdaySpace.s12),
            DuplicatePaymentBanner(
              groupCount: duplicateGroups.length,
              onTap: () => showTdayAuthoringModal<void>(
                context: context,
                builder: (_) => DuplicatePaymentMergeDialog(
                  store: _store,
                  groups: duplicateGroups,
                ),
              ),
            ),
          ],
          if (lowConfidence.isNotEmpty) ...[
            const SizedBox(height: TdaySpace.s12),
            LowConfidenceReviewBanner(
              count: lowConfidence.length,
              onTap: () => _openReviewDialog(lowConfidence),
            ),
          ],
          const SizedBox(height: TdaySpace.s12),
          if (isDesktop)
            PaymentDataTable(
              payments: payments,
              categories: _store.categories,
              activities: _store.activities,
              selectedIds: _selectedIds,
              onToggleSelect: (id) {
                setState(() {
                  if (!_selectedIds.remove(id)) _selectedIds.add(id);
                });
              },
              onTapPayment: _openEditDialog,
            )
          else
            PaymentDateGroupList(
              payments: payments,
              categories: _store.categories,
              onTapPayment: _openEditDialog,
            ),
        ] else if (_segment == LedgerSegment.subscriptions) ...[
          SubscriptionListView(
            subscriptions: _store.subscriptions,
            nowUtc: _nowUtc,
            onTapSubscription: _openSubscriptionDialog,
          ),
        ] else ...[
          BudgetProgressListView(
            store: _store,
            monthKey: _monthKey,
            onTapCategoryBudget: _openBudgetDialog,
          ),
        ],
      ],
    );
  }

  Widget _buildMobileTitleRow(BuildContext context, {required bool isMobile}) {
    final scheme = Theme.of(context).colorScheme;
    final strings = TdayStrings(languageCode: _store.appSettings.languageCode);
    return Row(
      children: [
        Text(strings.ledger, style: Theme.of(context).textTheme.headlineSmall),
        if (isMobile) ...[
          const SizedBox(width: TdaySpace.s8),
          TextButton(
            onPressed: () => context.go(TdayRoute.stats),
            child: Text(
              strings.stats,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTopControlBar(BuildContext context) {
    final tabBar = TdayPillTabBar<LedgerSegment>(
      items: const [
        TdayPillTabItem(value: LedgerSegment.expenses, label: '지출 내역'),
        TdayPillTabItem(value: LedgerSegment.subscriptions, label: '구독·고정비'),
        TdayPillTabItem(value: LedgerSegment.budgets, label: '정산·예산'),
      ],
      selected: _segment,
      onChanged: (next) => setState(() => _segment = next),
    );

    final primaryAction = switch (_segment) {
      LedgerSegment.expenses => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OutlinedButton.icon(
            onPressed: _openCsvUpload,
            icon: const Icon(Icons.upload_file_outlined, size: 18),
            label: const Text('명세서 CSV 업로드'),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
            ),
          ),
          const SizedBox(width: TdaySpace.s8),
          FilledButton.icon(
            onPressed: _openAddExpenseDialog,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('지출 추가'),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
            ),
          ),
        ],
      ),
      LedgerSegment.subscriptions => FilledButton.icon(
        key: const ValueKey('ledger_add_subscription_btn'),
        onPressed: () => _openSubscriptionDialog(),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('구독 추가'),
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TdayRadius.full),
          ),
        ),
      ),
      LedgerSegment.budgets => FilledButton.icon(
        key: const ValueKey('ledger_edit_budget_btn'),
        onPressed: () => _openBudgetDialog(),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('예산 설정 및 수정'),
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TdayRadius.full),
          ),
        ),
      ),
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 740) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tabBar,
              const SizedBox(height: TdaySpace.s12),
              Align(
                alignment: Alignment.centerRight,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: primaryAction,
                ),
              ),
            ],
          );
        }
        return Row(
          children: [
            SizedBox(width: 340, child: tabBar),
            const Spacer(),
            primaryAction,
          ],
        );
      },
    );
  }

  Widget _buildFilterBar(BuildContext context, {required bool isDesktop}) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final expenseCats = _store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    final selectedCatName = _selectedCategoryId == 'all'
        ? '전체'
        : (expenseCats
                  .where((c) => c.id == _selectedCategoryId)
                  .firstOrNull
                  ?.name ??
              '전체');
    final statusLabel = switch (_statusFilter) {
      'normal' => '정상만',
      'dutch' => '더치페이',
      'cancelled' => '취소 · 환불',
      'review' => '검토 필요',
      _ => '정상 · 취소',
    };
    final monthNum = _nowUtc.toLocal().month;

    final searchBox = SizedBox(
      width: isDesktop ? 230 : double.infinity,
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
        onChanged: (v) => setState(() => _searchQuery = v),
      ),
    );

    final filterPills = Wrap(
      spacing: TdaySpace.s8,
      runSpacing: TdaySpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        PopupMenuButton<bool>(
          tooltip: '기간 필터',
          onSelected: (v) => setState(() => _monthOnlyFilter = v),
          itemBuilder: (_) => [
            const PopupMenuItem(value: false, child: Text('전체 기간')),
            PopupMenuItem(value: true, child: Text('$monthNum월만 보기')),
          ],
          child: _FilterPillLabel(
            text: '기간: ${_monthOnlyFilter ? "$monthNum월" : "전체"}',
          ),
        ),
        PopupMenuButton<String>(
          tooltip: '카테고리 필터',
          onSelected: (v) => setState(() => _selectedCategoryId = v),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'all', child: Text('전체')),
            for (final c in expenseCats)
              PopupMenuItem(value: c.id, child: Text(c.name)),
          ],
          child: _FilterPillLabel(text: '카테고리: $selectedCatName'),
        ),
        PopupMenuButton<String>(
          tooltip: '상태 필터',
          onSelected: (v) => setState(() => _statusFilter = v),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'all', child: Text('정상 · 취소 (전체)')),
            PopupMenuItem(value: 'normal', child: Text('정상만')),
            PopupMenuItem(value: 'dutch', child: Text('더치페이')),
            PopupMenuItem(value: 'cancelled', child: Text('취소 · 환불')),
            PopupMenuItem(value: 'review', child: Text('검토 필요')),
          ],
          child: _FilterPillLabel(text: '상태: $statusLabel'),
        ),
      ],
    );

    final bulkActions = _selectedIds.isEmpty
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '선택 ${_selectedIds.length}건',
                style: tt.labelMedium?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              PopupMenuButton<String>(
                onSelected: _bulkChangeCategory,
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
              const SizedBox(width: TdaySpace.s8),
              TdayAuthoringDestructiveButton(
                label: '선택 삭제 (${_selectedIds.length}건)',
                tooltip: '선택한 지출 삭제',
                onPressed: _bulkDeleteSelected,
              ),
            ],
          );

    if (!isDesktop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          searchBox,
          const SizedBox(height: TdaySpace.s8),
          filterPills,
          if (bulkActions != null) ...[
            const SizedBox(height: TdaySpace.s8),
            Align(alignment: Alignment.centerRight, child: bulkActions),
          ],
        ],
      );
    }

    return Row(
      children: [
        searchBox,
        const SizedBox(width: TdaySpace.s12),
        Expanded(child: filterPills),
        if (bulkActions != null) ...[
          const SizedBox(width: TdaySpace.s12),
          bulkActions,
        ],
      ],
    );
  }
}

class _FilterPillLabel extends StatelessWidget {
  const _FilterPillLabel({required this.text});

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
