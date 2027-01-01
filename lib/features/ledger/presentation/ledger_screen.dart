import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'card_statement_import_modal.dart';
import 'ledger_dialogs.dart';
import 'ledger_expense_overview.dart';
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
  String _statusFilter =
      'all'; // all | normal | inflow | dutch | cancelled | review
  final bool _monthOnlyFilter = true;
  bool _calendarExpanded = false;
  bool _desktopTableMode = false;
  DateTime? _selectedDateFilter;
  late DateTime _focusedMonth;
  final Set<String> _selectedIds = {};

  DateTime get _nowUtc => (widget.clock ?? defaultClock)();

  @override
  void initState() {
    super.initState();
    final local = _nowUtc.toLocal();
    _focusedMonth = DateTime(local.year, local.month, 1);
  }

  String get _monthKey =>
      '${_focusedMonth.year}-${_focusedMonth.month.toString().padLeft(2, '0')}';

  void _changeFocusedMonth(int delta) {
    setState(() {
      _focusedMonth = DateTime(
        _focusedMonth.year,
        _focusedMonth.month + delta,
        1,
      );
      _selectedDateFilter = null;
    });
  }

  Future<void> _pickFocusedMonth() async {
    final picked = await showTdayDatePicker(
      context: context,
      initialDate: _focusedMonth,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _focusedMonth = DateTime(picked.year, picked.month, 1);
      _selectedDateFilter = null;
    });
  }

  void _toggleSelectedDate(DateTime day) {
    setState(() {
      if (_selectedDateFilter != null &&
          _selectedDateFilter!.year == day.year &&
          _selectedDateFilter!.month == day.month &&
          _selectedDateFilter!.day == day.day) {
        _selectedDateFilter = null;
      } else {
        _selectedDateFilter = DateTime(day.year, day.month, day.day);
      }
    });
  }

  List<LedgerFeedEntry> _filteredEntries() => buildLedgerFeedEntries(
    payments: _store.payments,
    debtLoans: _store.debtLoans,
    focusedMonth: _focusedMonth,
    monthOnlyFilter: _monthOnlyFilter,
    selectedDateFilter: _selectedDateFilter,
    searchQuery: _searchQuery,
    selectedCategoryId: _selectedCategoryId,
    statusFilter: _statusFilter,
  );

  List<PaymentLog> _filteredPaymentsForTable(List<LedgerFeedEntry> entries) =>
      entries.map((e) => e.payment).whereType<PaymentLog>().toList();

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

  Future<void> _openStatementImport() async {
    final result = await showCardStatementImportModal(
      context,
      clock: widget.clock ?? defaultClock,
    );
    if (result == null || result.importedCount <= 0 || !mounted) return;
    setState(() {
      _focusedMonth = DateTime(
        result.primaryMonthLocal.year,
        result.primaryMonthLocal.month,
        1,
      );
      _selectedDateFilter = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    showTdayMessengerSnackBar(
      messenger,
      message: '카드·금액 내역 ${result.importedCount}건을 가져왔습니다.',
      action: result.createdIds.isEmpty
          ? null
          : SnackBarAction(
              label: '되돌리기',
              onPressed: () {
                for (final id in result.createdIds) {
                  _store.deletePayment(id);
                }
              },
            ),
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

  void _openDebtLoanDialog([DebtLoanRecord? existing]) {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => DebtLoanEditDialog(store: _store, existing: existing),
    );
  }

  void _openAddExpenseDialog() {
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => ManualExpenseAddDialog(store: _store),
    );
  }

  void _bulkDeleteSelected() {
    final deletedIds = _selectedIds.toList();
    if (deletedIds.isEmpty) return;
    for (final id in deletedIds) {
      _store.deletePayment(id);
    }
    setState(() => _selectedIds.clear());
    final messenger = ScaffoldMessenger.maybeOf(context);
    showTdayMessengerSnackBar(
      messenger,
      message: '선택한 지출 ${deletedIds.length}건을 삭제했습니다.',
      action: SnackBarAction(
        label: '되돌리기',
        onPressed: () {
          for (final id in deletedIds) {
            _store.restorePayment(id);
          }
        },
      ),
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
    final entries = _filteredEntries();
    final tablePayments = _filteredPaymentsForTable(entries);
    final lowConfidence = _store.payments
        .where((p) => p.lowConfidenceReview)
        .toList();
    final duplicateGroups = _store.findDuplicatePayments();
    final totalProgress = _store.monthlyTotalBudgetProgress(_monthKey);
    final nowLocal = _nowUtc.toLocal();
    final pad = isMobile ? TdaySpace.s16 : TdaySpace.s24;
    final useInnerScroll = isDesktop && maxHeight.isFinite && maxHeight >= 500;

    final heroCard = TdayLedgerOverviewHeroCard(
      focusedMonth: _focusedMonth,
      nowLocal: nowLocal,
      payments: _store.payments,
      debtLoans: _store.debtLoans,
      categories: _store.categories,
      budgetLimit: totalProgress.limit,
      selectedCategoryId: _selectedCategoryId,
      selectedDateFilter: _selectedDateFilter,
      calendarExpanded: isDesktop ? true : _calendarExpanded,
      onChangeMonth: _changeFocusedMonth,
      onPickMonth: _pickFocusedMonth,
      onOpenStats: () => context.go(TdayRoute.stats),
      onToggleCategory: (catId) => setState(() => _selectedCategoryId = catId),
      onToggleCalendarExpanded: () =>
          setState(() => _calendarExpanded = !_calendarExpanded),
      onSelectDate: _toggleSelectedDate,
    );

    final filterStrip = LedgerExpenseFilterStrip(
      isDesktop: isDesktop,
      categories: _store.categories,
      selectedCategoryId: _selectedCategoryId,
      statusFilter: _statusFilter,
      selectedDateFilter: _selectedDateFilter,
      reviewCount: lowConfidence.length,
      desktopTableMode: _desktopTableMode,
      selectedIds: _selectedIds,
      onSearchChanged: (v) => setState(() => _searchQuery = v),
      onStatusChanged: (v) => setState(() => _statusFilter = v),
      onCategoryChanged: (v) => setState(() => _selectedCategoryId = v),
      onClearDateFilter: () => setState(() => _selectedDateFilter = null),
      onToggleDesktopTableMode: (v) => setState(() {
        _desktopTableMode = v;
        if (!v) _selectedIds.clear();
      }),
      onBulkChangeCategory: _bulkChangeCategory,
      onBulkDeleteSelected: _bulkDeleteSelected,
    );

    final banners = <Widget>[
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
    ];

    final topHeaders = <Widget>[
      if (!TdayDesktopShellScope.isActive(context) || !isDesktop) ...[
        _buildMobileTitleRow(context, showTitleTabs: !isDesktop),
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
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 392,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heroCard,
                            const SizedBox(height: TdaySpace.s12),
                            _DesktopSubscriptionMiniCard(
                              subscriptions: _store.subscriptions,
                              nowLocal: nowLocal,
                              onTapSubscriptions: () => setState(
                                () => _segment = LedgerSegment.subscriptions,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s24),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          filterStrip,
                          ...banners,
                          const SizedBox(height: TdaySpace.s12),
                          Expanded(
                            child: _desktopTableMode
                                ? PaymentDataTable(
                                    payments: tablePayments,
                                    categories: _store.categories,
                                    activities: _store.activities,
                                    selectedIds: _selectedIds,
                                    expandHeight: true,
                                    onToggleSelect: (id) {
                                      setState(() {
                                        if (!_selectedIds.remove(id)) {
                                          _selectedIds.add(id);
                                        }
                                      });
                                    },
                                    onTapPayment: _openEditDialog,
                                  )
                                : LedgerDateGroupedFeed(
                                    entries: entries,
                                    categories: _store.categories,
                                    showMonthInDateHeader: !_monthOnlyFilter,
                                    scrollable: true,
                                    onTapPayment: _openEditDialog,
                                    onTapDebtLoan: _openDebtLoanDialog,
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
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
                  onTapAddDebtLoan: () => _openDebtLoanDialog(),
                  onTapEditDebtLoan: (record) => _openDebtLoanDialog(record),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final segmentContent = KeyedSubtree(
      key: ValueKey('ledger_segment_${_segment.name}'),
      child: switch (_segment) {
        LedgerSegment.expenses => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heroCard,
            const SizedBox(height: TdaySpace.s12),
            filterStrip,
            ...banners,
            const SizedBox(height: TdaySpace.s12),
            if (isDesktop && _desktopTableMode)
              PaymentDataTable(
                payments: tablePayments,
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
              LedgerDateGroupedFeed(
                entries: entries,
                categories: _store.categories,
                showMonthInDateHeader: !_monthOnlyFilter,
                onTapPayment: _openEditDialog,
                onTapDebtLoan: _openDebtLoanDialog,
              ),
          ],
        ),
        LedgerSegment.subscriptions => SubscriptionListView(
          subscriptions: _store.subscriptions,
          nowUtc: _nowUtc,
          onTapSubscription: _openSubscriptionDialog,
        ),
        LedgerSegment.budgets => BudgetProgressListView(
          store: _store,
          monthKey: _monthKey,
          onTapCategoryBudget: _openBudgetDialog,
          onTapAddDebtLoan: () => _openDebtLoanDialog(),
          onTapEditDebtLoan: (record) => _openDebtLoanDialog(record),
        ),
      },
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, pad, pad, TdaySpace.listBottom),
      children: [
        ...topHeaders,
        TdaySwipeTabView(
          selectedIndex: _segment.index,
          tabCount: LedgerSegment.values.length,
          enabled: !isDesktop,
          onSelectIndex: (idx) =>
              setState(() => _segment = LedgerSegment.values[idx]),
          child: segmentContent,
        ),
      ],
    );
  }

  Widget _buildMobileTitleRow(
    BuildContext context, {
    required bool showTitleTabs,
  }) {
    final strings = TdayStrings(languageCode: _store.appSettings.languageCode);
    if (!showTitleTabs) {
      return Text(
        strings.ledger,
        style: Theme.of(context).textTheme.headlineSmall,
      );
    }
    return LedgerStatsTitleTabs(
      isLedgerSelected: true,
      onSelectLedger: () {},
      onSelectStats: () => context.go(TdayRoute.stats),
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
      LedgerSegment.expenses => Wrap(
        spacing: TdaySpace.s8,
        runSpacing: TdaySpace.s8,
        alignment: WrapAlignment.end,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('ledger_import_statement_btn'),
            onPressed: _openStatementImport,
            icon: const Icon(Icons.document_scanner_outlined, size: 18),
            label: const Text('카드·내역 가져오기'),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
            ),
          ),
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
      LedgerSegment.budgets => Wrap(
        spacing: TdaySpace.s8,
        runSpacing: TdaySpace.s8,
        alignment: WrapAlignment.end,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('ledger_edit_budget_btn'),
            onPressed: () => _openBudgetDialog(),
            icon: const Icon(Icons.tune_rounded, size: 18),
            label: const Text('예산 설정 및 수정'),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
            ),
          ),
          FilledButton.icon(
            key: const ValueKey('ledger_add_debt_loan_btn'),
            onPressed: () => _openDebtLoanDialog(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('정산·대여 추가'),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
            ),
          ),
        ],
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
              Align(alignment: Alignment.centerRight, child: primaryAction),
            ],
          );
        }
        return Row(
          children: [
            SizedBox(width: 384, child: tabBar),
            const SizedBox(width: TdaySpace.s12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: primaryAction,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DesktopSubscriptionMiniCard extends StatelessWidget {
  const _DesktopSubscriptionMiniCard({
    required this.subscriptions,
    required this.nowLocal,
    required this.onTapSubscriptions,
  });

  final List<Subscription> subscriptions;
  final DateTime nowLocal;
  final VoidCallback onTapSubscriptions;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final active = subscriptions.where((s) => s.isActive).toList()
      ..sort(
        (a, b) => a
            .upcomingBillingDateLocal(nowLocal)
            .compareTo(b.upcomingBillingDateLocal(nowLocal)),
      );
    final monthlyEq = active.fold<int>(
      0,
      (sum, s) => sum + s.monthlyEquivalentAmount,
    );
    final nextDays = active.isEmpty
        ? null
        : active.first.daysUntilNextBilling(nowLocal);

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        side: BorderSide(color: tday.luminousBorder.withValues(alpha: 0.45)),
      ),
      child: InkWell(
        onTap: onTapSubscriptions,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '구독 · 고정비 (월 환산)',
                      style: tt.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s4),
                    Text(
                      '${formatKrw(monthlyEq)} / 월',
                      style: TdayTypography.numberMedium.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      active.isEmpty
                          ? '등록된 구독 없음'
                          : '활성 ${active.length}건 · 다음 ${nextDays == 0 ? '오늘' : 'D-$nextDays'} (${active.first.name})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
