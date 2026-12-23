import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;

/// Validates month (`1..12`) and day (`1..31`), plus calendar-day bounds
/// when [year] is supplied. Returns `null` when valid.
String? validateMonthDayInput({
  String? monthText,
  required String dayText,
  int? year,
  bool requireMonth = true,
}) {
  int? month;
  if (requireMonth) {
    month = int.tryParse((monthText ?? '').trim());
    if (month == null || month < 1 || month > 12) {
      return '월은 1~12 사이로 입력해 주세요.';
    }
  }
  final day = int.tryParse(dayText.trim());
  if (day == null || day < 1 || day > 31) {
    return '일은 1~31 사이로 입력해 주세요.';
  }
  if (year != null && month != null) {
    final maxDay = DateTime(year, month + 1, 0).day;
    if (day > maxDay) {
      return '$month월은 1~$maxDay일까지만 입력할 수 있습니다.';
    }
  }
  return null;
}

class _DateValidationWarningBanner extends StatelessWidget {
  const _DateValidationWarningBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s12,
        vertical: TdaySpace.s8,
      ),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        border: Border.all(color: cs.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: cs.error),
          const SizedBox(width: TdaySpace.s8),
          Expanded(
            child: Text(
              message,
              style: tt.bodySmall?.copyWith(
                color: cs.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog for reviewing and editing low-confidence LLM-parsed payments.
class LowConfidenceReviewDialog extends StatefulWidget {
  const LowConfidenceReviewDialog({
    super.key,
    required this.store,
    required this.items,
  });

  final TdayStore store;
  final List<PaymentLog> items;

  @override
  State<LowConfidenceReviewDialog> createState() =>
      _LowConfidenceReviewDialogState();
}

class _LowConfidenceReviewDialogState extends State<LowConfidenceReviewDialog> {
  late final Map<String, TextEditingController> _merchantCtrls;
  late final Map<String, TextEditingController> _amountCtrls;
  late final Map<String, String> _categoryIds;

  @override
  void initState() {
    super.initState();
    _merchantCtrls = {
      for (final p in widget.items)
        p.id: TextEditingController(text: p.merchant),
    };
    _amountCtrls = {
      for (final p in widget.items)
        p.id: TextEditingController(text: p.amount.toString()),
    };
    _categoryIds = {for (final p in widget.items) p.id: p.categoryId};
  }

  @override
  void dispose() {
    for (final c in _merchantCtrls.values) {
      c.dispose();
    }
    for (final c in _amountCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _confirmItem(PaymentLog item) {
    final merchant = _merchantCtrls[item.id]?.text.trim() ?? item.merchant;
    final amount =
        int.tryParse(_amountCtrls[item.id]?.text.trim() ?? '') ?? item.amount;
    final catId = _categoryIds[item.id] ?? item.categoryId;
    widget.store.upsertPayment(
      item.copyWith(
        merchant: merchant.isEmpty ? item.merchant : merchant,
        amount: amount,
        categoryId: catId,
        lowConfidenceReview: false,
        sourceVersion: SourceVersion.userEdited,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final expenseCats = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();

    return TdayAuthoringShell(
      heroIcon: Icons.fact_check_outlined,
      title: '검토 필요 결제 항목',
      subtitle: widget.items.isEmpty
          ? null
          : 'AI가 확신하지 못한 결제 ${widget.items.length}건',
      cancelLabel: '닫기',
      submitLabel: widget.items.isNotEmpty ? '모두 승인' : '확인',
      onSubmit: () {
        for (final item in widget.items) {
          _confirmItem(item);
        }
        Navigator.of(context).pop();
      },
      children: [
        if (widget.items.isEmpty)
          const TdayAuthoringSectionCard(
            icon: Icons.check_circle_outline,
            title: '검토 완료',
            child: Text('검토가 필요한 항목이 없습니다.'),
          )
        else
          for (final item in widget.items)
            TdayAuthoringSectionCard(
              icon: Icons.receipt_long_outlined,
              title: item.merchant,
              trailing: FilledButton.tonal(
                onPressed: () {
                  _confirmItem(item);
                  Navigator.of(context).pop();
                },
                child: const Text('승인'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _merchantCtrls[item.id],
                          decoration: TdayAuthoringInputDecoration.of(
                            context,
                            hintText: '가맹점',
                          ),
                        ),
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _amountCtrls[item.id],
                          keyboardType: TextInputType.number,
                          decoration: TdayAuthoringInputDecoration.of(
                            context,
                            hintText: '금액',
                            suffixText: '원',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: TdaySpace.s12),
                  TdayAuthoringCategoryPicker(
                    categories: expenseCats,
                    selectedId: _categoryIds[item.id],
                    onSelected: (c) =>
                        setState(() => _categoryIds[item.id] = c.id),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

enum _PaymentStatusMode { normal, partialRefund, cancelled }

/// Dialog for editing payment details: status, Dutch-pay, ActivityBlock link, and ChangeLog.
class PaymentEditDialog extends StatefulWidget {
  const PaymentEditDialog({
    super.key,
    required this.store,
    required this.payment,
  });

  final TdayStore store;
  final PaymentLog payment;

  @override
  State<PaymentEditDialog> createState() => _PaymentEditDialogState();
}

class _PaymentEditDialogState extends State<PaymentEditDialog> {
  late String _categoryId;
  late _PaymentStatusMode _statusMode;
  late bool _isDutchPay;
  String? _activityBlockId;
  late TextEditingController _merchantController;
  late TextEditingController _amountController;
  late TextEditingController _refundController;
  late TextEditingController _myShareController;
  late TextEditingController _yearController;
  late TextEditingController _monthController;
  late TextEditingController _dayController;
  late TextEditingController _timeController;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.payment.categoryId;
    _statusMode = widget.payment.isCancelled
        ? _PaymentStatusMode.cancelled
        : widget.payment.isRefund || widget.payment.refundedAmount > 0
        ? _PaymentStatusMode.partialRefund
        : _PaymentStatusMode.normal;
    _isDutchPay = widget.payment.isDutchPay;
    _activityBlockId = widget.payment.activityBlockId;
    _merchantController = TextEditingController(text: widget.payment.merchant);
    _amountController = TextEditingController(
      text: (widget.payment.originalTotalAmount ?? widget.payment.amount)
          .toString(),
    );
    _refundController = TextEditingController(
      text: widget.payment.refundedAmount.toString(),
    );
    _myShareController = TextEditingController(
      text: (widget.payment.myShareAmount ?? widget.payment.amount).toString(),
    );
    final local = widget.payment.timestampUtc.toLocal();
    _yearController = TextEditingController(text: local.year.toString());
    _monthController = TextEditingController(text: local.month.toString());
    _dayController = TextEditingController(text: local.day.toString());
    _timeController = TextEditingController(
      text:
          '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}',
    );
  }

  @override
  void dispose() {
    _merchantController.dispose();
    _amountController.dispose();
    _refundController.dispose();
    _myShareController.dispose();
    _yearController.dispose();
    _monthController.dispose();
    _dayController.dispose();
    _timeController.dispose();
    super.dispose();
  }

  String? get _dateError {
    final year =
        int.tryParse(_yearController.text.trim()) ??
        widget.payment.timestampUtc.toLocal().year;
    return validateMonthDayInput(
      monthText: _monthController.text,
      dayText: _dayController.text,
      year: year,
    );
  }

  Future<void> _pickPaymentDate() async {
    final currentLocal = widget.payment.timestampUtc.toLocal();
    final year = int.tryParse(_yearController.text.trim()) ?? currentLocal.year;
    final month =
        (int.tryParse(_monthController.text.trim()) ?? currentLocal.month)
            .clamp(1, 12);
    final maxDay = DateTime(year, month + 1, 0).day;
    final day = (int.tryParse(_dayController.text.trim()) ?? currentLocal.day)
        .clamp(1, maxDay);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(year, month, day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _yearController.text = picked.year.toString();
        _monthController.text = picked.month.toString();
        _dayController.text = picked.day.toString();
      });
    }
  }

  void _deletePayment() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    widget.store.deletePayment(widget.payment.id);
    final latest = widget.store.changeLogs.isNotEmpty
        ? widget.store.changeLogs.last
        : null;
    Navigator.of(context).pop();
    if (latest != null) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text('${widget.payment.merchant} 지출을 삭제했습니다.'),
          action: SnackBarAction(
            label: '되돌리기',
            onPressed: () => widget.store.revertChangeLog(latest.id),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final expenseCategories = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    final activities = widget.store.activities;
    final totalAmt =
        int.tryParse(_amountController.text.trim()) ?? widget.payment.amount;
    final myShareAmt = int.tryParse(_myShareController.text.trim()) ?? totalAmt;
    final settleAmt = (totalAmt - myShareAmt).clamp(0, totalAmt);
    final linkedBlock = _activityBlockId == null
        ? null
        : activities.where((a) => a.id == _activityBlockId).firstOrNull;
    final localTime = widget.payment.timestampUtc.toLocal();
    final monthKey =
        '${localTime.year}-${localTime.month.toString().padLeft(2, '0')}';
    final budgetProg = widget.store.budgetProgress(_categoryId, monthKey);
    final budgetPct = budgetProg.limit <= 0
        ? 0
        : ((budgetProg.spent / budgetProg.limit) * 100).round();

    return TdayAuthoringShell(
      heroIcon: Icons.receipt_long_outlined,
      title: '지출 내역 수정 · 삭제',
      subtitle: '타임라인·가계부 지출의 금액, 상태, 연결 일과를 수정하거나 삭제합니다',
      leadingFooterAction: TdayAuthoringDestructiveButton(
        label: '지출 삭제',
        tooltip: '지출 삭제',
        onPressed: _deletePayment,
      ),
      submitLabel: '지출 저장',
      onSubmit: _dateError != null
          ? null
          : () {
              if (_dateError != null) return;
              final local = widget.payment.timestampUtc.toLocal();
              final year =
                  int.tryParse(_yearController.text.trim()) ?? local.year;
              final month = int.parse(_monthController.text.trim());
              final day = int.parse(_dayController.text.trim());
              final timeParts = _timeController.text.trim().split(':');
              final hour = timeParts.isNotEmpty
                  ? (int.tryParse(timeParts[0]) ?? local.hour).clamp(0, 23)
                  : local.hour;
              final minute = timeParts.length > 1
                  ? (int.tryParse(timeParts[1]) ?? local.minute).clamp(0, 59)
                  : local.minute;
              final nextTimestampUtc = DateTime(
                year,
                month,
                day,
                hour,
                minute,
              ).toUtc();

              final merchant = _merchantController.text.trim().isEmpty
                  ? widget.payment.merchant
                  : _merchantController.text.trim();
              final totalAmount =
                  int.tryParse(_amountController.text.trim()) ??
                  widget.payment.amount;
              final refundAmount =
                  _statusMode == _PaymentStatusMode.partialRefund
                  ? (int.tryParse(_refundController.text.trim()) ?? 0)
                  : 0;
              final myShare = _isDutchPay
                  ? (int.tryParse(_myShareController.text.trim()) ??
                        totalAmount)
                  : null;
              widget.store.upsertPayment(
                widget.payment.copyWith(
                  timestampUtc: nextTimestampUtc,
                  merchant: merchant,
                  categoryId: _categoryId,
                  activityBlockId: _activityBlockId,
                  clearActivityBlockId: _activityBlockId == null,
                  amount: totalAmount,
                  originalTotalAmount: _isDutchPay ? totalAmount : null,
                  myShareAmount: myShare,
                  isCancelled: _statusMode == _PaymentStatusMode.cancelled,
                  isRefund: _statusMode == _PaymentStatusMode.partialRefund,
                  refundedAmount: refundAmount,
                  isDutchPay: _isDutchPay,
                  lowConfidenceReview: false,
                  sourceVersion: SourceVersion.userEdited,
                ),
              );
              Navigator.of(context).pop();
            },
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.payments_outlined,
          title: '가맹점 & 결제 금액',
          trailing: TextButton.icon(
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                builder: (_) => ChangeLogSheet(
                  logs: widget.store.changeLogs
                      .where((l) => l.entityId == widget.payment.id)
                      .toList(),
                  onRevert: widget.store.revertChangeLog,
                ),
              );
            },
            icon: const Icon(Icons.history, size: 16),
            label: const Text('변경 이력'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _merchantController,
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '가맹점',
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _amountController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: _isDutchPay ? '총 결제 금액' : '결제 금액',
                        suffixText: '원',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s12),
              TdayAuthoringIconTileRow<_PaymentStatusMode>(
                options: const [
                  TdayAuthoringIconTileOption(
                    value: _PaymentStatusMode.normal,
                    label: '정상 결제',
                    icon: Icons.check_circle_outline,
                  ),
                  TdayAuthoringIconTileOption(
                    value: _PaymentStatusMode.partialRefund,
                    label: '부분 환불',
                    icon: Icons.replay_outlined,
                  ),
                  TdayAuthoringIconTileOption(
                    value: _PaymentStatusMode.cancelled,
                    label: '전액 취소',
                    icon: Icons.cancel_outlined,
                  ),
                ],
                selected: _statusMode,
                onSelected: (v) => setState(() => _statusMode = v),
              ),
              if (_statusMode == _PaymentStatusMode.partialRefund) ...[
                const SizedBox(height: TdaySpace.s12),
                TextField(
                  controller: _refundController,
                  keyboardType: TextInputType.number,
                  decoration: TdayAuthoringInputDecoration.of(
                    context,
                    hintText: '환불 금액',
                    suffixText: '원',
                  ),
                ),
              ],
              const SizedBox(height: TdaySpace.s8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('더치페이 (내 부담금만 반영)'),
                value: _isDutchPay,
                onChanged: (val) => setState(() => _isDutchPay = val),
              ),
              if (_isDutchPay) ...[
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: _myShareController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: TdayAuthoringInputDecoration.of(
                    context,
                    hintText: '내 부담금',
                    suffixText: '원',
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(TdaySpace.s12),
                        decoration: BoxDecoration(
                          color: tday.mint.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(TdayRadius.md),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('내 실부담금', style: tt.labelSmall),
                            Text(
                              formatKrw(myShareAmt),
                              style: tt.titleSmall?.tabular.copyWith(
                                color: tday.success,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(TdaySpace.s12),
                        decoration: BoxDecoration(
                          color: tday.lavender.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(TdayRadius.md),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('정산 받을 금액', style: tt.labelSmall),
                            Text(
                              formatKrw(settleAmt),
                              style: tt.titleSmall?.tabular.copyWith(
                                color: cs.tertiary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '결제 일시 (월 1~12 · 일 1~31)',
          trailing: IconButton(
            tooltip: '달력에서 선택',
            onPressed: _pickPaymentDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: TextField(
                      controller: _yearController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '년',
                        suffixText: '년',
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      controller: _monthController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '월 (1~12)',
                        suffixText: '월',
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      controller: _dayController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '일 (1~31)',
                        suffixText: '일',
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  SizedBox(
                    width: 92,
                    child: TextField(
                      controller: _timeController,
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: 'HH:mm',
                      ),
                    ),
                  ),
                ],
              ),
              if (_dateError != null) ...[
                const SizedBox(height: TdaySpace.s8),
                _DateValidationWarningBanner(message: _dateError!),
              ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리',
          child: TdayAuthoringCategoryPicker(
            categories: expenseCategories,
            selectedId: _categoryId,
            onSelected: (c) => setState(() => _categoryId = c.id),
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.link_outlined,
          title: '연결된 일과 블록 & 월 예산 반영',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (linkedBlock != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: TdaySpace.s8,
                  ),
                  decoration: BoxDecoration(
                    color: tday.lavender.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(TdayRadius.lg),
                    border: Border.all(
                      color: cs.tertiary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '연결됨 · 시간대 매칭',
                              style: tt.labelSmall?.copyWith(
                                color: cs.tertiary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              linkedBlock.title,
                              style: tt.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(72, 36),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () =>
                            setState(() => _activityBlockId = null),
                        child: const Text('연결 해제'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
              ],
              DropdownButtonFormField<String?>(
                initialValue: activities.any((a) => a.id == _activityBlockId)
                    ? _activityBlockId
                    : null,
                decoration: TdayAuthoringInputDecoration.of(context),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('연결 안 함'),
                  ),
                  ...activities.map(
                    (a) => DropdownMenuItem<String?>(
                      value: a.id,
                      child: Text(a.title, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: (val) => setState(() => _activityBlockId = val),
              ),
              const SizedBox(height: TdaySpace.s12),
              TdayAiConfidenceShieldBar(
                label: budgetProg.limit > 0
                    ? '월 예산 $budgetPct% (${formatKrw(budgetProg.spent)})'
                    : '월 지출 ${formatKrw(budgetProg.spent)}',
                percent: budgetProg.limit > 0 ? budgetPct : 100,
                shieldLabel: '🔒 온디바이스 원장 보호',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Modal dialog for uploading/pasting a CSV statement with preview and duplicate check.
class CsvStatementUploadDialog extends StatefulWidget {
  const CsvStatementUploadDialog({super.key, required this.store});

  final TdayStore store;

  @override
  State<CsvStatementUploadDialog> createState() =>
      _CsvStatementUploadDialogState();
}

class _CsvStatementUploadDialogState extends State<CsvStatementUploadDialog> {
  final _controller = TextEditingController();
  String? _status;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<_CsvPreviewRow> _parsePreview() {
    final sheet = parseCsv(_controller.text);
    if (sheet.length <= 1) return const [];
    final rows = <_CsvPreviewRow>[];
    for (var i = 1; i < sheet.length; i++) {
      final row = sheet[i];
      if (row.length < 3) continue;
      final dateStr = row[0].trim();
      final merchant = row[1].trim();
      final amount = int.tryParse(row[2].replaceAll(',', '').trim()) ?? 0;
      final catName = row.length >= 4 ? row[3].trim() : '기타';
      if (merchant.isEmpty || amount <= 0) continue;
      final parsedDate = _tryParseStrictDate(dateStr);
      final isDup =
          parsedDate != null &&
          widget.store.payments.any(
            (p) =>
                p.merchant == merchant &&
                p.amount == amount &&
                formatDateKey(p.timestampUtc.toLocal()) ==
                    formatDateKey(parsedDate.toLocal()),
          );
      rows.add(
        _CsvPreviewRow(
          timestampUtc: parsedDate ?? DateTime.now().toUtc(),
          merchant: merchant,
          amount: amount,
          categoryName: catName.isEmpty ? '기타' : catName,
          isDuplicate: isDup,
          hasInvalidDate: parsedDate == null,
        ),
      );
    }
    return rows;
  }

  DateTime? _tryParseStrictDate(String raw) {
    final normalized = raw.replaceAll('.', '-').trim();
    final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:\s+(\d{1,2}):(\d{1,2}))?')
        .firstMatch(normalized);
    if (m == null) return DateTime.tryParse(normalized)?.toUtc();
    final year = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    final day = int.parse(m.group(3)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final maxDay = DateTime(year, month + 1, 0).day;
    if (day > maxDay) return null;
    final hour = int.tryParse(m.group(4) ?? '0') ?? 0;
    final minute = int.tryParse(m.group(5) ?? '0') ?? 0;
    return DateTime(
      year,
      month,
      day,
      hour.clamp(0, 23),
      minute.clamp(0, 59),
    ).toUtc();
  }

  String _resolveCategoryId(String name) {
    final existing = widget.store.categories
        .where(
          (c) =>
              c.name == name &&
              (c.type == CategoryType.expense || c.type == CategoryType.both),
        )
        .firstOrNull;
    if (existing != null) return existing.id;
    final newId = 'cat_imp_${name.hashCode.abs()}';
    widget.store.upsertCategory(
      Category(
        id: newId,
        name: name,
        type: CategoryType.expense,
        tone: TdayTone.values.first,
        iconName: 'receipt_long',
      ),
    );
    return newId;
  }

  void _importCsv() {
    final preview = _parsePreview();
    if (preview.isEmpty) {
      setState(() => _status = '가져올 데이터 행이 없습니다.');
      return;
    }
    if (preview.any((r) => r.hasInvalidDate)) {
      setState(() => _status = '날짜 오류 행이 있습니다 (월 1~12, 일 1~31 범위 확인).');
      return;
    }
    var imported = 0;
    for (var i = 0; i < preview.length; i++) {
      final row = preview[i];
      if (row.isDuplicate) continue;
      final catId = _resolveCategoryId(row.categoryName);
      widget.store.upsertPayment(
        PaymentLog(
          id: 'csv_${DateTime.now().microsecondsSinceEpoch}_$i',
          timestampUtc: row.timestampUtc,
          amount: row.amount,
          merchant: row.merchant,
          categoryId: catId,
          sourceVersion: SourceVersion.imported,
        ),
      );
      imported++;
    }
    Navigator.of(context).pop(imported);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _parsePreview();
    final hasInvalidDates = preview.any((r) => r.hasInvalidDate);
    return TdayAuthoringShell(
      heroIcon: Icons.upload_file_outlined,
      title: '명세서 CSV 업로드',
      subtitle: '카드/은행 명세서 CSV 내용을 붙여넣어 일괄 등록합니다.',
      cancelLabel: '닫기',
      submitLabel: '가져오기',
      onSubmit: hasInvalidDates ? null : _importCsv,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.description_outlined,
          title: 'CSV 데이터',
          trailing: TextButton(
            onPressed: () {
              _controller.text =
                  '일시,가맹점,금액,카테고리\n2026-12-12 18:30,교보문고,18500,도서';
              setState(() => _status = null);
            },
            child: const Text('예시 양식 채우기'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                maxLines: 5,
                onChanged: (_) => setState(() => _status = null),
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '일시,가맹점,금액,카테고리',
                ),
              ),
              if (_status != null) ...[
                const SizedBox(height: TdaySpace.s8),
                Text(
                  _status!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.preview_outlined,
          title: '미리보기',
          badgeText: '${preview.length}건',
          child: preview.isEmpty
              ? const Text('CSV를 입력하면 가져올 항목이 표시됩니다.')
              : Column(
                  children: [
                    for (final r in preview.take(4))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${r.merchant} (${r.categoryName})'),
                        subtitle: Text(formatDateKey(r.timestampUtc.toLocal())),
                        trailing: Text(
                          r.hasInvalidDate
                              ? '날짜 오류'
                              : r.isDuplicate
                              ? '중복 제외'
                              : formatKrw(r.amount),
                          style: Theme.of(context).textTheme.bodySmall?.tabular
                              .copyWith(
                                color: r.hasInvalidDate
                                    ? Theme.of(context).colorScheme.error
                                    : null,
                              ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _CsvPreviewRow {
  const _CsvPreviewRow({
    required this.timestampUtc,
    required this.merchant,
    required this.amount,
    required this.categoryName,
    required this.isDuplicate,
    this.hasInvalidDate = false,
  });

  final DateTime timestampUtc;
  final String merchant;
  final int amount;
  final String categoryName;
  final bool isDuplicate;
  final bool hasInvalidDate;
}

/// Dialog for creating, editing, or deleting a Subscription.
class SubscriptionEditDialog extends StatefulWidget {
  const SubscriptionEditDialog({
    super.key,
    required this.store,
    this.subscription,
    this.initialCycle = SubscriptionBillingCycle.monthly,
  });

  final TdayStore store;
  final Subscription? subscription;
  final SubscriptionBillingCycle initialCycle;

  @override
  State<SubscriptionEditDialog> createState() => _SubscriptionEditDialogState();
}

class _SubscriptionEditDialogState extends State<SubscriptionEditDialog> {
  late SubscriptionBillingCycle _billingCycle;
  late String _categoryId;
  late TextEditingController _nameCtrl;
  late TextEditingController _amountCtrl;
  late TextEditingController _monthCtrl;
  late TextEditingController _dayCtrl;
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    final sub = widget.subscription;
    _billingCycle = sub?.billingCycle ?? widget.initialCycle;
    final initialMonth = sub?.effectiveBillingMonth ?? DateTime.now().month;
    _categoryId = sub?.categoryId ?? 'cat_sub';
    _nameCtrl = TextEditingController(text: sub?.name ?? '');
    _amountCtrl = TextEditingController(
      text: sub != null ? sub.amount.toString() : '',
    );
    _monthCtrl = TextEditingController(text: initialMonth.toString());
    _dayCtrl = TextEditingController(text: (sub?.billingDay ?? 1).toString());
    _isActive = sub?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _monthCtrl.dispose();
    _dayCtrl.dispose();
    super.dispose();
  }

  String? get _dateError => validateMonthDayInput(
    monthText: _monthCtrl.text,
    dayText: _dayCtrl.text,
    requireMonth: _billingCycle == SubscriptionBillingCycle.yearly,
  );

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.subscription != null;
    final isYearly = _billingCycle == SubscriptionBillingCycle.yearly;
    final parsedAmount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    final expenseCategories = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    final scheme = Theme.of(context).colorScheme;

    return TdayAuthoringShell(
      heroIcon: Icons.autorenew_outlined,
      title: isEdit ? '구독 수정' : '구독 추가',
      subtitle: isYearly ? '연 1회 결제되는 연간 구독을 관리합니다.' : '매월 반복되는 정기 결제를 관리합니다.',
      leadingFooterAction: isEdit
          ? TdayAuthoringDestructiveButton(
              label: '삭제',
              tooltip: '구독 삭제',
              onPressed: () {
                widget.store.deleteSubscription(widget.subscription!.id);
                Navigator.of(context).pop();
              },
            )
          : null,
      onSubmit: _dateError != null
          ? null
          : () {
              if (_dateError != null) return;
              final name = _nameCtrl.text.trim();
              final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
              final day = int.parse(_dayCtrl.text.trim());
              if (name.isEmpty || amount <= 0) return;
              final now = DateTime.now().toUtc();
              final month = isYearly ? int.parse(_monthCtrl.text.trim()) : null;
              widget.store.upsertSubscription(
                Subscription(
                  id:
                      widget.subscription?.id ??
                      'sub_${now.microsecondsSinceEpoch}',
                  name: name,
                  amount: amount,
                  billingDay: day,
                  categoryId: _categoryId,
                  isActive: _isActive,
                  billingCycle: _billingCycle,
                  billingMonth: month,
                  nextBillingDateUtc: Subscription.computeNextBillingDateUtc(
                    nowUtc: now,
                    billingCycle: _billingCycle,
                    billingDay: day,
                    billingMonth: month,
                  ),
                ),
              );
              Navigator.of(context).pop();
            },
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.event_repeat_rounded,
          title: '구독 주기',
          child: TdayAuthoringIconTileRow<SubscriptionBillingCycle>(
            options: const [
              TdayAuthoringIconTileOption(
                value: SubscriptionBillingCycle.monthly,
                label: '월간 구독',
                icon: Icons.calendar_view_month_outlined,
              ),
              TdayAuthoringIconTileOption(
                value: SubscriptionBillingCycle.yearly,
                label: '연간 구독',
                icon: Icons.event_repeat_rounded,
              ),
            ],
            selected: _billingCycle,
            onSelected: (v) => setState(() => _billingCycle = v),
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.subscriptions_outlined,
          title: '서비스 및 금액',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '서비스명 (예: 넷플릭스)',
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: isYearly ? '연간 결제 금액' : '월간 결제 금액',
                  suffixText: '원',
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: isYearly
                    ? const ['49,000', '99,000', '149,000', '290,000']
                    : const ['4,900', '9,900', '14,900', '19,900'],
                onTap: (label) {
                  setState(() {
                    _amountCtrl.text = label.replaceAll(',', '');
                  });
                },
              ),
              if (parsedAmount > 0) ...[
                const SizedBox(height: TdaySpace.s8),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(TdaySpace.s12),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(TdayRadius.md),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isYearly ? '연간 실결제' : '월간 실결제',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                            Text(
                              formatKrw(parsedAmount),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.tabular
                                  .copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(TdaySpace.s12),
                        decoration: BoxDecoration(
                          color: scheme.tertiaryContainer.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(TdayRadius.md),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '월 환산 참고액',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                            Text(
                              '${formatKrw(isYearly ? (parsedAmount / 12).round() : parsedAmount)} / 월',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.tabular
                                  .copyWith(
                                    color: scheme.onTertiaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.calendar_today_outlined,
          title: '결제일 및 상태',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isYearly)
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('sub_billing_month_field'),
                        controller: _monthCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: TdayAuthoringInputDecoration.of(
                          context,
                          hintText: '결제 월 (1~12)',
                          suffixText: '월',
                        ),
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('sub_billing_day_field'),
                        controller: _dayCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: TdayAuthoringInputDecoration.of(
                          context,
                          hintText: '결제일 (1~31)',
                          suffixText: '일',
                        ),
                      ),
                    ),
                  ],
                )
              else
                TextField(
                  key: const ValueKey('sub_billing_day_field'),
                  controller: _dayCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: TdayAuthoringInputDecoration.of(
                    context,
                    hintText: '매월 결제일 (1~31)',
                    suffixText: '일',
                  ),
                ),
              if (_dateError != null) ...[
                const SizedBox(height: TdaySpace.s8),
                _DateValidationWarningBanner(message: _dateError!),
              ],
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: const ['1일', '10일', '15일', '25일'],
                onTap: (label) {
                  setState(() {
                    _dayCtrl.text = label.replaceAll('일', '');
                  });
                },
              ),
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  const Expanded(child: Text('활성 구독')),
                  Switch(
                    value: _isActive,
                    onChanged: (v) => setState(() => _isActive = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (expenseCategories.isNotEmpty)
          TdayAuthoringSectionCard(
            icon: Icons.category_outlined,
            title: '카테고리',
            child: TdayAuthoringCategoryPicker(
              categories: expenseCategories,
              selectedId: _categoryId,
              onSelected: (c) => setState(() => _categoryId = c.id),
            ),
          ),
      ],
    );
  }
}

/// Dialog for creating or updating a category Budget.
class BudgetEditDialog extends StatefulWidget {
  const BudgetEditDialog({
    super.key,
    required this.store,
    required this.monthKey,
    this.initialCategoryId,
  });

  final TdayStore store;
  final String monthKey;
  final String? initialCategoryId;

  @override
  State<BudgetEditDialog> createState() => _BudgetEditDialogState();
}

class _BudgetEditDialogState extends State<BudgetEditDialog> {
  late String _categoryId;
  late TextEditingController _limitCtrl;

  @override
  void initState() {
    super.initState();
    final cats = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    _categoryId =
        widget.initialCategoryId ??
        (cats.isNotEmpty ? cats.first.id : 'cat_food');
    final existing = widget.store.budgets
        .where(
          (b) => b.categoryId == _categoryId && b.monthKey == widget.monthKey,
        )
        .firstOrNull;
    _limitCtrl = TextEditingController(
      text: (existing?.limitAmount ?? 300000).toString(),
    );
  }

  @override
  void dispose() {
    _limitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    final existing = widget.store.budgets
        .where(
          (b) => b.categoryId == _categoryId && b.monthKey == widget.monthKey,
        )
        .firstOrNull;
    final progress = widget.store.budgetProgress(_categoryId, widget.monthKey);
    final previewLimit = int.tryParse(_limitCtrl.text.trim()) ?? 0;
    final previewRatio = previewLimit <= 0
        ? 0.0
        : (progress.spent / previewLimit);
    final scheme = Theme.of(context).colorScheme;
    final barColor = previewLimit <= 0
        ? scheme.onSurfaceVariant
        : previewRatio >= 1.0
        ? scheme.error
        : previewRatio >= 0.8
        ? scheme.tertiary
        : scheme.primary;

    return TdayAuthoringShell(
      heroIcon: Icons.savings_outlined,
      title: '예산 설정 / 수정',
      subtitle: '${widget.monthKey} 월간 카테고리 목표 예산',
      leadingFooterAction: existing != null
          ? TextButton(
              onPressed: () {
                widget.store.deleteBudget(existing.id);
                Navigator.of(context).pop();
              },
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              child: const Text('예산 해제'),
            )
          : null,
      onSubmit: () {
        final limit = int.tryParse(_limitCtrl.text.trim()) ?? 0;
        if (limit <= 0) return;
        widget.store.upsertBudget(
          Budget(
            id: existing?.id ?? 'bud_${_categoryId}_${widget.monthKey}',
            categoryId: _categoryId,
            monthKey: widget.monthKey,
            limitAmount: limit,
          ),
        );
        Navigator.of(context).pop();
      },
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리 선택',
          badgeText: '이번 달 ${formatKrw(progress.spent)}',
          child: TdayAuthoringCategoryPicker(
            categories: cats,
            selectedId: _categoryId,
            onSelected: (c) {
              setState(() {
                _categoryId = c.id;
                final b = widget.store.budgets
                    .where(
                      (e) =>
                          e.categoryId == c.id && e.monthKey == widget.monthKey,
                    )
                    .firstOrNull;
                _limitCtrl.text = (b?.limitAmount ?? 300000).toString();
              });
            },
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.track_changes_outlined,
          title: '월 목표 예산',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _limitCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '월 목표 예산',
                  suffixText: '원',
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: const ['10만', '30만', '50만', '100만'],
                onTap: (label) {
                  final val = switch (label) {
                    '10만' => '100000',
                    '30만' => '300000',
                    '50만' => '500000',
                    '100만' => '1000000',
                    _ => '300000',
                  };
                  setState(() => _limitCtrl.text = val);
                },
              ),
              const SizedBox(height: TdaySpace.s12),
              Row(
                children: [
                  Text(
                    '현재 진행률',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const Spacer(),
                  Text(
                    previewLimit <= 0
                        ? '예산 미설정'
                        : '${(previewRatio * 100).round()}%',
                    style: Theme.of(context).textTheme.labelMedium?.tabular
                        .copyWith(color: barColor),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s4),
              ClipRRect(
                borderRadius: BorderRadius.circular(TdayRadius.full),
                child: LinearProgressIndicator(
                  value: previewLimit <= 0 ? 0.0 : previewRatio.clamp(0.0, 1.0),
                  minHeight: 8,
                  color: barColor,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Dialog for manually adding a new expense payment.
class ManualExpenseAddDialog extends StatefulWidget {
  const ManualExpenseAddDialog({super.key, required this.store});

  final TdayStore store;

  @override
  State<ManualExpenseAddDialog> createState() => _ManualExpenseAddDialogState();
}

class _ManualExpenseAddDialogState extends State<ManualExpenseAddDialog> {
  late TextEditingController _yearCtrl;
  late TextEditingController _monthCtrl;
  late TextEditingController _dayCtrl;
  late TextEditingController _timeCtrl;
  late TextEditingController _merchantCtrl;
  late TextEditingController _amountCtrl;
  late String _categoryId;
  String? _activityId;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _yearCtrl = TextEditingController(text: now.year.toString());
    _monthCtrl = TextEditingController(text: now.month.toString());
    _dayCtrl = TextEditingController(text: now.day.toString());
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    _timeCtrl = TextEditingController(text: '$hh:$mm');
    _merchantCtrl = TextEditingController();
    _amountCtrl = TextEditingController();
    final cats = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    _categoryId = cats.isNotEmpty ? cats.first.id : 'cat_food';
  }

  @override
  void dispose() {
    _yearCtrl.dispose();
    _monthCtrl.dispose();
    _dayCtrl.dispose();
    _timeCtrl.dispose();
    _merchantCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  String? get _dateError {
    final year = int.tryParse(_yearCtrl.text.trim()) ?? DateTime.now().year;
    return validateMonthDayInput(
      monthText: _monthCtrl.text,
      dayText: _dayCtrl.text,
      year: year,
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final year = int.tryParse(_yearCtrl.text.trim()) ?? now.year;
    final month = (int.tryParse(_monthCtrl.text.trim()) ?? now.month).clamp(
      1,
      12,
    );
    final maxDay = DateTime(year, month + 1, 0).day;
    final day = (int.tryParse(_dayCtrl.text.trim()) ?? now.day).clamp(
      1,
      maxDay,
    );
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(year, month, day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _yearCtrl.text = picked.year.toString();
        _monthCtrl.text = picked.month.toString();
        _dayCtrl.text = picked.day.toString();
      });
    }
  }

  void _save() {
    if (_dateError != null) return;
    final merchant = _merchantCtrl.text.trim();
    final amount =
        int.tryParse(_amountCtrl.text.trim().replaceAll(',', '')) ?? 0;
    if (merchant.isEmpty || amount <= 0) return;

    final year = int.tryParse(_yearCtrl.text.trim()) ?? DateTime.now().year;
    final month = int.parse(_monthCtrl.text.trim());
    final day = int.parse(_dayCtrl.text.trim());
    final timeParts = _timeCtrl.text.trim().split(':');
    final hour = timeParts.isNotEmpty
        ? (int.tryParse(timeParts[0]) ?? 12).clamp(0, 23)
        : 12;
    final minute = timeParts.length > 1
        ? (int.tryParse(timeParts[1]) ?? 0).clamp(0, 59)
        : 0;
    final occurredAtUtc = DateTime(year, month, day, hour, minute).toUtc();

    final id = 'pay_manual_${DateTime.now().microsecondsSinceEpoch}';
    widget.store.upsertPayment(
      PaymentLog(
        id: id,
        timestampUtc: occurredAtUtc,
        amount: amount,
        merchant: merchant,
        categoryId: _categoryId,
        activityBlockId: _activityId,
        sourceVersion: SourceVersion.userEdited,
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cats = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();

    return TdayAuthoringShell(
      heroIcon: Icons.add_card_outlined,
      title: '지출 추가',
      subtitle: '직접 결제 내역을 기록합니다.',
      onSubmit: _dateError != null ? null : _save,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.storefront_outlined,
          title: '가맹점 및 금액',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _merchantCtrl,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '가맹점 / 내용',
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '금액',
                  suffixText: '원',
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: const ['5,000', '10,000', '15,000', '30,000'],
                onTap: (label) {
                  _amountCtrl.text = label.replaceAll(',', '');
                },
              ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리',
          child: TdayAuthoringCategoryPicker(
            categories: cats,
            selectedId: _categoryId,
            onSelected: (c) => setState(() => _categoryId = c.id),
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '일시 및 연결 일과',
          trailing: IconButton(
            tooltip: '달력에서 선택',
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: TextField(
                      controller: _yearCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '년',
                        suffixText: '년',
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('expense_add_month_field'),
                      controller: _monthCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '월 (1~12)',
                        suffixText: '월',
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('expense_add_day_field'),
                      controller: _dayCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '일 (1~31)',
                        suffixText: '일',
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  SizedBox(
                    width: 92,
                    child: TextField(
                      controller: _timeCtrl,
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: 'HH:mm',
                      ),
                    ),
                  ),
                ],
              ),
              if (_dateError != null) ...[
                const SizedBox(height: TdaySpace.s8),
                _DateValidationWarningBanner(message: _dateError!),
              ],
              const SizedBox(height: TdaySpace.s12),
              DropdownButtonFormField<String?>(
                initialValue: _activityId,
                decoration: TdayAuthoringInputDecoration.of(context),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('연결 안 함'),
                  ),
                  ...widget.store.activities.map(
                    (a) => DropdownMenuItem<String?>(
                      value: a.id,
                      child: Text(a.title, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _activityId = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Banner prompting the user to review and merge duplicate payments.
class DuplicatePaymentBanner extends StatelessWidget {
  const DuplicatePaymentBanner({
    super.key,
    required this.groupCount,
    required this.onTap,
  });

  final int groupCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.secondaryContainer,
      child: ListTile(
        leading: Icon(Icons.merge_type, color: scheme.onSecondaryContainer),
        title: Text(
          '중복 의심 결제 $groupCount건',
          style: TextStyle(color: scheme.onSecondaryContainer),
        ),
        trailing: TextButton(onPressed: onTap, child: const Text('병합 검토')),
      ),
    );
  }
}

/// Dialog for reviewing and merging duplicate payment groups.
class DuplicatePaymentMergeDialog extends StatefulWidget {
  const DuplicatePaymentMergeDialog({
    super.key,
    required this.store,
    required this.groups,
  });

  final TdayStore store;
  final List<List<PaymentLog>> groups;

  @override
  State<DuplicatePaymentMergeDialog> createState() =>
      _DuplicatePaymentMergeDialogState();
}

class _DuplicatePaymentMergeDialogState
    extends State<DuplicatePaymentMergeDialog> {
  late List<List<PaymentLog>> _groups = List.of(widget.groups);

  void _mergeGroup(List<PaymentLog> group) {
    if (group.length < 2) return;
    widget.store.mergeDuplicatePayments(
      group.first.id,
      group.skip(1).map((p) => p.id).toList(),
    );
    setState(() {
      _groups = widget.store.findDuplicatePayments();
    });
    if (_groups.isEmpty && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _mergeAll() {
    for (final group in _groups) {
      if (group.length < 2) continue;
      widget.store.mergeDuplicatePayments(
        group.first.id,
        group.skip(1).map((p) => p.id).toList(),
      );
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return TdayAuthoringShell(
      heroIcon: Icons.merge_type_rounded,
      title: '중복 결제 병합',
      subtitle: '동일 시각·금액 중복 의심 결제를 로컬에서 병합합니다',
      cancelLabel: '닫기',
      submitLabel: '모두 병합',
      onSubmit: _groups.isEmpty ? null : _mergeAll,
      children: [
        if (_groups.isEmpty)
          const TdayAuthoringSectionCard(
            icon: Icons.check_circle_outline,
            title: '병합 완료',
            child: Text('중복 의심 결제가 없습니다.'),
          )
        else ...[
          TdayAuthoringSectionCard(
            icon: Icons.compare_arrows_rounded,
            title: '중복 탐지 후보 (${_groups.length}건)',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _groups.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s8),
                  Builder(
                    builder: (context) {
                      final group = _groups[i];
                      final first = group.first;
                      final local = first.timestampUtc.toLocal();
                      final dateStr =
                          '${local.month}/${local.day} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
                      return Container(
                        padding: const EdgeInsets.all(TdaySpace.s12),
                        decoration: BoxDecoration(
                          color: tday.sky.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(TdayRadius.lg),
                          border: Border.all(
                            color: cs.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${first.merchant} (${group.length}건)',
                                    style: tt.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$dateStr · ${formatKrw(first.amount)}',
                                    style: tt.bodySmall?.tabular.copyWith(
                                      color: tday.authoringCardMutedFg,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () => _mergeGroup(group),
                              child: const Text('1건 남기고 병합'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: TdaySpace.s12),
                const TdayAiConfidenceShieldBar(
                  label: '중복 일치율',
                  percent: 99,
                  shieldLabel: '🔒 로컬 중복 탐지',
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Authoring modal for creating or editing a [DebtLoanRecord].
class DebtLoanEditDialog extends StatefulWidget {
  const DebtLoanEditDialog({super.key, required this.store, this.existing});

  final TdayStore store;
  final DebtLoanRecord? existing;

  @override
  State<DebtLoanEditDialog> createState() => _DebtLoanEditDialogState();
}

class _DebtLoanEditDialogState extends State<DebtLoanEditDialog> {
  late DebtLoanKind _kind;
  late TextEditingController _counterpartyController;
  late TextEditingController _titleController;
  late TextEditingController _amountController;
  late TextEditingController _memoController;
  DateTime? _dueDateLocal;
  late bool _syncTodo;
  late bool _recordAsExpenseWhenSettled;
  late String _categoryId;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? DebtLoanKind.payable;
    _counterpartyController = TextEditingController(
      text: e?.counterparty ?? '',
    );
    _titleController = TextEditingController(text: e?.title ?? '');
    _amountController = TextEditingController(
      text: e != null && e.amount > 0 ? '${e.amount}' : '',
    );
    _memoController = TextEditingController(text: e?.memo ?? '');
    _dueDateLocal = e?.dueDateUtc?.toLocal();
    _syncTodo = e?.linkedTodoId != null;
    _recordAsExpenseWhenSettled = e?.recordAsExpenseWhenSettled ?? true;
    _categoryId = e?.categoryId ?? 'cat_etc';
  }

  @override
  void dispose() {
    _counterpartyController.dispose();
    _titleController.dispose();
    _amountController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  void _applyQuickAmount(String label) {
    if (label == '초기화') {
      setState(() => _amountController.text = '');
      return;
    }
    final current = int.tryParse(_amountController.text.trim()) ?? 0;
    final delta = switch (label) {
      '+1만' => 10000,
      '+5만' => 50000,
      '+10만' => 100000,
      _ => 0,
    };
    setState(() => _amountController.text = '${current + delta}');
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final initial = _dueDateLocal ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dueDateLocal = DateTime(picked.year, picked.month, picked.day, 9);
      _syncTodo = true;
    });
  }

  void _submit() {
    final counterparty = _counterpartyController.text.trim();
    final title = _titleController.text.trim();
    final amount = int.tryParse(_amountController.text.trim()) ?? 0;
    if (counterparty.isEmpty) {
      setState(() => _validationError = '상대방 이름을 입력해 주세요.');
      return;
    }
    if (title.isEmpty) {
      setState(() => _validationError = '내용을 입력해 주세요.');
      return;
    }
    if (amount <= 0) {
      setState(() => _validationError = '금액을 1원 이상 입력해 주세요.');
      return;
    }

    final existing = widget.existing;
    final now = DateTime.now().toUtc();
    final record = DebtLoanRecord(
      id: existing?.id ?? 'debt_${now.microsecondsSinceEpoch}',
      kind: _kind,
      counterparty: counterparty,
      title: title,
      amount: amount,
      dueDateUtc: _dueDateLocal?.toUtc(),
      isSettled: existing?.isSettled ?? false,
      settledAtUtc: existing?.settledAtUtc,
      memo: _memoController.text.trim().isEmpty
          ? null
          : _memoController.text.trim(),
      linkedTodoId: existing?.linkedTodoId,
      linkedPaymentId: existing?.linkedPaymentId,
      recordAsExpenseWhenSettled: _kind == DebtLoanKind.payable
          ? _recordAsExpenseWhenSettled
          : false,
      categoryId: _categoryId,
      createdAtUtc: existing?.createdAtUtc ?? now,
      updatedAtUtc: now,
    );

    widget.store.upsertDebtLoan(
      record,
      syncTodo: _dueDateLocal != null && _syncTodo,
    );
    Navigator.of(context).pop(true);
  }

  void _delete() {
    final existing = widget.existing;
    if (existing == null) return;
    widget.store.deleteDebtLoan(existing.id);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final expenseCategories = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    final dueLabel = _dueDateLocal == null
        ? '미지정'
        : '${_dueDateLocal!.year}.${_dueDateLocal!.month.toString().padLeft(2, '0')}.${_dueDateLocal!.day.toString().padLeft(2, '0')}';

    return TdayAuthoringShell(
      heroIcon: Icons.handshake_outlined,
      title: widget.existing == null ? '받을 돈 · 갚을 돈 추가' : '받을 돈 · 갚을 돈 수정',
      subtitle: '지인 간 정산·대여 내역을 관리하고 선택적으로 캘린더 할 일과 연동합니다',
      leadingFooterAction: widget.existing == null
          ? null
          : TdayAuthoringDestructiveButton(
              label: '삭제',
              tooltip: '삭제',
              onPressed: _delete,
            ),
      submitLabel: widget.existing == null ? '추가하기' : '저장하기',
      onSubmit: _submit,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.swap_horiz_rounded,
          title: '유형 선택',
          child: TdayPillTabBar<DebtLoanKind>(
            compact: true,
            items: const [
              TdayPillTabItem(value: DebtLoanKind.payable, label: '갚을 돈 (빌림)'),
              TdayPillTabItem(
                value: DebtLoanKind.receivable,
                label: '받을 돈 (빌려줌)',
              ),
            ],
            selected: _kind,
            onChanged: (value) => setState(() => _kind = value),
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        TdayAuthoringSectionCard(
          icon: Icons.person_outline_rounded,
          title: '상대방 · 내용',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('debt_loan_counterparty_field'),
                controller: _counterpartyController,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '상대방 (예: 레기, 루멘님)',
                ),
                onChanged: (_) => setState(() => _validationError = null),
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                key: const ValueKey('debt_loan_title_field'),
                controller: _titleController,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '내용 (예: 티켓값, 점심 더치)',
                ),
                onChanged: (_) => setState(() => _validationError = null),
              ),
            ],
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        TdayAuthoringSectionCard(
          icon: Icons.payments_outlined,
          title: '금액',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('debt_loan_amount_field'),
                controller: _amountController,
                keyboardType: TextInputType.number,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '예: 150000',
                  suffixText: '원',
                ),
                onChanged: (_) => setState(() => _validationError = null),
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: const ['+1만', '+5만', '+10만', '초기화'],
                onTap: _applyQuickAmount,
              ),
            ],
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        TdayAuthoringSectionCard(
          icon: Icons.event_available_outlined,
          title: '마감일 · 캘린더 연동',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('debt_loan_due_date_btn'),
                    onPressed: _pickDueDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text('마감일: $dueLabel'),
                  ),
                  if (_dueDateLocal != null)
                    TextButton(
                      onPressed: () => setState(() {
                        _dueDateLocal = null;
                        _syncTodo = false;
                      }),
                      child: const Text('마감일 지우기'),
                    ),
                ],
              ),
              if (_dueDateLocal != null) ...[
                const SizedBox(height: TdaySpace.s8),
                SwitchListTile.adaptive(
                  key: const ValueKey('debt_loan_sync_todo_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('캘린더 할 일로도 함께 등록'),
                  subtitle: const Text('완료 시 정산 상태와 양방향으로 동기화됩니다'),
                  value: _syncTodo,
                  onChanged: (v) => setState(() => _syncTodo = v),
                ),
              ],
            ],
          ),
        ),
        if (_kind == DebtLoanKind.payable) ...[
          const SizedBox(height: TdaySpace.s12),
          TdayAuthoringSectionCard(
            icon: Icons.account_balance_wallet_outlined,
            title: '가계부 지출 연동',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile.adaptive(
                  key: const ValueKey('debt_loan_record_expense_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('갚기 완료 시 가계부 지출로 자동 기록'),
                  subtitle: const Text('정산 완료 전까지는 월 지출 합계에 포함되지 않습니다'),
                  value: _recordAsExpenseWhenSettled,
                  onChanged: (v) =>
                      setState(() => _recordAsExpenseWhenSettled = v),
                ),
                if (_recordAsExpenseWhenSettled &&
                    expenseCategories.isNotEmpty) ...[
                  const SizedBox(height: TdaySpace.s8),
                  TdayAuthoringCategoryPicker(
                    categories: expenseCategories,
                    selectedId: _categoryId,
                    onSelected: (cat) => setState(() => _categoryId = cat.id),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: TdaySpace.s12),
        TdayAuthoringSectionCard(
          icon: Icons.notes_rounded,
          title: '메모 (선택)',
          child: TextField(
            key: const ValueKey('debt_loan_memo_field'),
            controller: _memoController,
            maxLines: 2,
            decoration: TdayAuthoringInputDecoration.of(
              context,
              hintText: '계좌번호, 정산 약속 등',
            ),
          ),
        ),
        if (_validationError != null) ...[
          const SizedBox(height: TdaySpace.s8),
          Text(
            _validationError!,
            style: tt.bodySmall?.copyWith(
              color: cs.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}
