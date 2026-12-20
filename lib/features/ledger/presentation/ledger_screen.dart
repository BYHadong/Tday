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
  String _statusFilter = 'all'; // all | normal | cancelled
  bool _showSearch = false;
  final Set<String> _selectedIds = {};

  DateTime get _nowUtc => (widget.clock ?? defaultClock)();

  String get _monthKey {
    final local = _nowUtc.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}';
  }

  List<PaymentLog> _filteredPayments() {
    final q = _searchQuery.trim().toLowerCase();
    return _store.payments.where((p) {
      if (q.isNotEmpty && !p.merchant.toLowerCase().contains(q)) return false;
      if (_selectedCategoryId != 'all' && p.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_statusFilter == 'normal' && (p.isCancelled || p.isRefund)) {
        return false;
      }
      if (_statusFilter == 'cancelled' && !p.isCancelled && !p.isRefund) {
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

  void _openSubscriptionDialog([Subscription? sub]) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => SubscriptionEditDialog(store: _store, subscription: sub),
    );
  }

  void _openBudgetDialog() {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => BudgetEditDialog(store: _store, monthKey: _monthKey),
    );
  }

  void _openAddExpenseDialog() {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => ManualExpenseAddDialog(store: _store),
    );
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
  }) {
    final payments = _filteredPayments();
    final lowConfidence = _store.payments
        .where((p) => p.lowConfidenceReview)
        .toList();
    final duplicateGroups = _store.findDuplicatePayments();
    final totalProgress = _store.monthlyTotalBudgetProgress(_monthKey);
    final pad = isMobile ? TdaySpace.s16 : TdaySpace.s24;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, pad, pad, TdaySpace.listBottom),
      children: [
        _buildHeader(context, isMobile: isMobile),
        const SizedBox(height: TdaySpace.s12),
        _buildSegmentBar(context),
        const SizedBox(height: TdaySpace.s16),
        if (_segment == LedgerSegment.expenses) ...[
          LedgerBudgetSummaryCard(
            monthLabel: '${_nowUtc.toLocal().month}월',
            spentAmount: totalProgress.spent,
            budgetLimit: totalProgress.limit,
          ),
          if (lowConfidence.isNotEmpty) ...[
            const SizedBox(height: TdaySpace.s12),
            LowConfidenceReviewBanner(
              count: lowConfidence.length,
              onTap: () => _openReviewDialog(lowConfidence),
            ),
          ],
          if (duplicateGroups.isNotEmpty) ...[
            const SizedBox(height: TdaySpace.s12),
            DuplicatePaymentBanner(
              groupCount: duplicateGroups.length,
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => DuplicatePaymentMergeDialog(
                  store: _store,
                  groups: duplicateGroups,
                ),
              ),
            ),
          ],
          const SizedBox(height: TdaySpace.s12),
          _buildFilterBar(context, isDesktop: isDesktop),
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
            onAddSubscription: () => _openSubscriptionDialog(),
            onTapSubscription: _openSubscriptionDialog,
          ),
        ] else ...[
          BudgetProgressListView(
            store: _store,
            monthKey: _monthKey,
            onEditBudget: _openBudgetDialog,
          ),
        ],
      ],
    );
  }

  Widget _buildHeader(BuildContext context, {required bool isMobile}) {
    final scheme = Theme.of(context).colorScheme;
    final strings = TdayStrings(languageCode: _store.appSettings.languageCode);
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Text(
                  strings.ledger,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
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
            ),
          ),
        ),
        IconButton(
          tooltip: '검색',
          onPressed: () => setState(() => _showSearch = !_showSearch),
          icon: const Icon(Icons.search),
        ),
        IconButton(
          tooltip: '내보내기/가져오기',
          onPressed: () => context.push(TdayRoute.exportImport),
          icon: const Icon(Icons.import_export),
        ),
        if (isMobile) ...[
          IconButton(
            tooltip: '지출 추가',
            onPressed: _openAddExpenseDialog,
            icon: const Icon(Icons.add),
          ),
          IconButton(
            tooltip: '명세서 CSV 업로드',
            onPressed: _openCsvUpload,
            icon: const Icon(Icons.upload_file),
          ),
        ] else ...[
          FilledButton.tonalIcon(
            onPressed: _openAddExpenseDialog,
            icon: const Icon(Icons.add),
            label: const Text('+ 지출 추가'),
          ),
          const SizedBox(width: TdaySpace.s8),
          FilledButton.tonalIcon(
            onPressed: _openCsvUpload,
            icon: const Icon(Icons.upload_file),
            label: const Text('+ 명세서 CSV'),
          ),
        ],
      ],
    );
  }

  Widget _buildSegmentBar(BuildContext context) {
    return SegmentedButton<LedgerSegment>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s8),
      ),
      segments: const [
        ButtonSegment(
          value: LedgerSegment.expenses,
          label: FittedBox(fit: BoxFit.scaleDown, child: Text('지출 내역')),
        ),
        ButtonSegment(
          value: LedgerSegment.subscriptions,
          label: FittedBox(fit: BoxFit.scaleDown, child: Text('구독·고정비')),
        ),
        ButtonSegment(
          value: LedgerSegment.budgets,
          label: FittedBox(fit: BoxFit.scaleDown, child: Text('정산·예산')),
        ),
      ],
      selected: {_segment},
      onSelectionChanged: (next) => setState(() => _segment = next.first),
    );
  }

  Widget _buildFilterBar(BuildContext context, {required bool isDesktop}) {
    final expenseCats = _store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_showSearch || isDesktop)
          Padding(
            padding: const EdgeInsets.only(bottom: TdaySpace.s8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '가맹점 검색...',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('전체'),
                labelPadding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s8,
                ),
                selected: _selectedCategoryId == 'all',
                onSelected: (_) => setState(() => _selectedCategoryId = 'all'),
              ),
              for (final cat in expenseCats) ...[
                const SizedBox(width: TdaySpace.s8),
                ChoiceChip(
                  avatar: TdayCategoryIcon(
                    iconName: cat.iconName,
                    categoryName: cat.name,
                    size: 16,
                  ),
                  label: Text(cat.name),
                  labelPadding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s8,
                  ),
                  selected: _selectedCategoryId == cat.id,
                  onSelected: (_) =>
                      setState(() => _selectedCategoryId = cat.id),
                ),
              ],
              const SizedBox(width: TdaySpace.s8),
              FilterChip(
                label: Text(_statusFilter == 'cancelled' ? '취소/환불만' : '정상만'),
                labelPadding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s8,
                ),
                selected: _statusFilter != 'all',
                onSelected: (selected) {
                  setState(() {
                    _statusFilter = selected
                        ? (_statusFilter == 'normal' ? 'cancelled' : 'normal')
                        : 'all';
                  });
                },
              ),
            ],
          ),
        ),
        if (isDesktop && _selectedIds.isNotEmpty) ...[
          const SizedBox(height: TdaySpace.s8),
          PopupMenuButton<String>(
            onSelected: _bulkChangeCategory,
            itemBuilder: (_) => expenseCats
                .map((c) => PopupMenuItem(value: c.id, child: Text(c.name)))
                .toList(),
            child: Chip(
              avatar: const Icon(Icons.edit, size: 16),
              label: Text('선택 ${_selectedIds.length}건 카테고리 변경'),
            ),
          ),
        ],
      ],
    );
  }
}
