import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'ledger_dialogs.dart';
import 'ledger_widgets.dart';

enum LedgerSegment { expenses, subscriptions, budgets }

/// SCR-005: 가계부 & 구독/고정비 관리 (Mobile + PC).
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({
    super.key,
    required this.store,
    this.onOpenStats,
    this.onOpenExportImport,
    this.clock,
  });

  final TdayStore store;
  final VoidCallback? onOpenStats;
  final VoidCallback? onOpenExportImport;
  final Clock? clock;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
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
    return widget.store.payments.where((p) {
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
    showDialog<void>(
      context: context,
      builder: (_) => LowConfidenceReviewDialog(store: widget.store, items: items),
    );
  }

  void _openEditDialog(PaymentLog payment) {
    showDialog<void>(
      context: context,
      builder: (_) => PaymentEditDialog(store: widget.store, payment: payment),
    );
  }

  void _openCsvUpload() {
    showDialog<int>(
      context: context,
      builder: (_) => CsvStatementUploadDialog(store: widget.store),
    );
  }

  void _openSubscriptionDialog([Subscription? sub]) {
    showDialog<void>(
      context: context,
      builder: (_) =>
          SubscriptionEditDialog(store: widget.store, subscription: sub),
    );
  }

  void _openBudgetDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => BudgetEditDialog(store: widget.store, monthKey: _monthKey),
    );
  }

  void _bulkChangeCategory(String categoryId) {
    for (final id in _selectedIds) {
      final p = widget.store.payments.where((e) => e.id == id).firstOrNull;
      if (p != null) {
        widget.store.upsertPayment(
          p.copyWith(categoryId: categoryId, sourceVersion: SourceVersion.userEdited),
        );
      }
    }
    setState(() => _selectedIds.clear());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        return TdayStateView(
          mode: widget.store.uiStateMode,
          emptyTitle: '가계부 내역이 없습니다',
          emptySubtitle: '결제 알림이나 명세서 CSV로 지출을 기록해보세요.',
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isDesktop = width >= 1024;
              final isMobile = width < 600;
              return _buildBody(context, isDesktop: isDesktop, isMobile: isMobile);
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
    final lowConfidence = widget.store.payments
        .where((p) => p.lowConfidenceReview)
        .toList();
    final totalProgress = widget.store.monthlyTotalBudgetProgress(_monthKey);
    final pad = isMobile ? TdaySpace.s16 : TdaySpace.s24;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, pad, pad, 96),
      children: [
        _buildHeader(context, isMobile: isMobile),
        const SizedBox(height: TdaySpace.s12),
        _buildSegmentBar(context),
        const SizedBox(height: TdaySpace.s16),
        if (_segment == LedgerSegment.expenses) ...[
          LedgerBudgetSummaryCard(
            monthLabel: '${_nowUtc.toLocal().month}월',
            spentAmount: totalProgress.spent,
            budgetLimit: totalProgress.limit > 0 ? totalProgress.limit : 1650000,
          ),
          if (lowConfidence.isNotEmpty) ...[
            const SizedBox(height: TdaySpace.s12),
            LowConfidenceReviewBanner(
              count: lowConfidence.length,
              onTap: () => _openReviewDialog(lowConfidence),
            ),
          ],
          const SizedBox(height: TdaySpace.s12),
          _buildFilterBar(context, isDesktop: isDesktop),
          const SizedBox(height: TdaySpace.s12),
          if (isDesktop)
            PaymentDataTable(
              payments: payments,
              categories: widget.store.categories,
              activities: widget.store.activities,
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
              categories: widget.store.categories,
              onTapPayment: _openEditDialog,
            ),
        ] else if (_segment == LedgerSegment.subscriptions) ...[
          SubscriptionListView(
            subscriptions: widget.store.subscriptions,
            nowUtc: _nowUtc,
            onAddSubscription: () => _openSubscriptionDialog(),
            onTapSubscription: _openSubscriptionDialog,
          ),
        ] else ...[
          BudgetProgressListView(
            store: widget.store,
            monthKey: _monthKey,
            onEditBudget: _openBudgetDialog,
          ),
        ],
      ],
    );
  }

  Widget _buildHeader(BuildContext context, {required bool isMobile}) {
    final scheme = Theme.of(context).colorScheme;
    const strings = TdayStrings();
    return Row(
      children: [
        Text(strings.ledger, style: Theme.of(context).textTheme.headlineSmall),
        if (isMobile && widget.onOpenStats != null) ...[
          const SizedBox(width: TdaySpace.s12),
          TextButton(
            onPressed: widget.onOpenStats,
            child: Text(
              strings.stats,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        const Spacer(),
        IconButton(
          tooltip: '검색',
          onPressed: () => setState(() => _showSearch = !_showSearch),
          icon: const Icon(Icons.search),
        ),
        if (widget.onOpenExportImport != null)
          IconButton(
            tooltip: '내보내기/가져오기',
            onPressed: widget.onOpenExportImport,
            icon: const Icon(Icons.import_export),
          ),
        if (isMobile)
          IconButton(
            tooltip: '명세서 CSV 업로드',
            onPressed: _openCsvUpload,
            icon: const Icon(Icons.upload_file),
          )
        else
          FilledButton.tonalIcon(
            onPressed: _openCsvUpload,
            icon: const Icon(Icons.upload_file),
            label: const Text('+ 명세서 CSV'),
          ),
      ],
    );
  }

  Widget _buildSegmentBar(BuildContext context) {
    return SegmentedButton<LedgerSegment>(
      segments: const [
        ButtonSegment(value: LedgerSegment.expenses, label: Text('지출 내역')),
        ButtonSegment(value: LedgerSegment.subscriptions, label: Text('구독·고정비')),
        ButtonSegment(value: LedgerSegment.budgets, label: Text('정산·예산')),
      ],
      selected: {_segment},
      onSelectionChanged: (next) => setState(() => _segment = next.first),
    );
  }

  Widget _buildFilterBar(BuildContext context, {required bool isDesktop}) {
    final expenseCats = widget.store.categories
        .where((c) => c.type == CategoryType.expense || c.type == CategoryType.both)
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
        Wrap(
          spacing: TdaySpace.s8,
          runSpacing: TdaySpace.s8,
          children: [
            ChoiceChip(
              label: const Text('전체'),
              selected: _selectedCategoryId == 'all',
              onSelected: (_) => setState(() => _selectedCategoryId = 'all'),
            ),
            for (final cat in expenseCats)
              ChoiceChip(
                label: Text(cat.name),
                selected: _selectedCategoryId == cat.id,
                onSelected: (_) => setState(() => _selectedCategoryId = cat.id),
              ),
            FilterChip(
              label: Text(_statusFilter == 'cancelled' ? '취소/환불만' : '정상만'),
              selected: _statusFilter != 'all',
              onSelected: (selected) {
                setState(() {
                  _statusFilter = selected
                      ? (_statusFilter == 'normal' ? 'cancelled' : 'normal')
                      : 'all';
                });
              },
            ),
            if (isDesktop && _selectedIds.isNotEmpty)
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
        ),
      ],
    );
  }
}
