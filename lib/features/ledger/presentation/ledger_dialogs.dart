import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;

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
    final scheme = Theme.of(context).colorScheme;
    final expenseCats = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();

    return AlertDialog(
      title: const Text('검토 필요 결제 항목'),
      content: SizedBox(
        width: 480,
        child: widget.items.isEmpty
            ? const Text('검토가 필요한 항목이 없습니다.')
            : ListView.separated(
                shrinkWrap: true,
                itemCount: widget.items.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: TdaySpace.s16),
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _merchantCtrls[item.id],
                              decoration: const InputDecoration(
                                labelText: '가맹점',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _amountCtrls[item.id],
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: '금액',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: TdaySpace.s8),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue:
                                  expenseCats.any(
                                    (c) => c.id == _categoryIds[item.id],
                                  )
                                  ? _categoryIds[item.id]
                                  : null,
                              decoration: const InputDecoration(
                                labelText: '카테고리',
                                isDense: true,
                              ),
                              items: expenseCats
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c.id,
                                      child: Text(c.name),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _categoryIds[item.id] = v);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          FilledButton.tonal(
                            onPressed: () {
                              _confirmItem(item);
                              Navigator.of(context).pop();
                            },
                            child: const Text('승인'),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
      ),
      actions: [
        if (widget.items.isNotEmpty)
          TextButton(
            onPressed: () {
              for (final item in widget.items) {
                _confirmItem(item);
              }
              Navigator.of(context).pop();
            },
            child: Text('모두 승인', style: TextStyle(color: scheme.primary)),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('닫기'),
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
  late TextEditingController _amountController;
  late TextEditingController _refundController;
  late TextEditingController _myShareController;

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
  }

  @override
  void dispose() {
    _amountController.dispose();
    _refundController.dispose();
    _myShareController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expenseCategories = widget.store.categories
        .where(
          (c) => c.type == CategoryType.expense || c.type == CategoryType.both,
        )
        .toList();
    final activities = widget.store.activities;

    return AlertDialog(
      title: Text(widget.payment.merchant),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: expenseCategories.any((c) => c.id == _categoryId)
                  ? _categoryId
                  : null,
              decoration: const InputDecoration(labelText: '카테고리'),
              items: expenseCategories
                  .map(
                    (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _categoryId = val);
              },
            ),
            const SizedBox(height: TdaySpace.s12),
            DropdownButtonFormField<String?>(
              initialValue: activities.any((a) => a.id == _activityBlockId)
                  ? _activityBlockId
                  : null,
              decoration: const InputDecoration(labelText: '연결 일과'),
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
            SegmentedButton<_PaymentStatusMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: _PaymentStatusMode.normal,
                  label: Text('정상'),
                ),
                ButtonSegment(
                  value: _PaymentStatusMode.partialRefund,
                  label: Text('부분 환불'),
                ),
                ButtonSegment(
                  value: _PaymentStatusMode.cancelled,
                  label: Text('전액 취소'),
                ),
              ],
              selected: {_statusMode},
              onSelectionChanged: (v) => setState(() => _statusMode = v.first),
            ),
            if (_statusMode == _PaymentStatusMode.partialRefund) ...[
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: _refundController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '환불 금액 (원)'),
              ),
            ],
            const SizedBox(height: TdaySpace.s8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('더치페이 (내 부담금만 반영)'),
              value: _isDutchPay,
              onChanged: (val) => setState(() => _isDutchPay = val),
            ),
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _isDutchPay ? '총 결제 금액 (원)' : '결제 금액 (원)',
              ),
            ),
            if (_isDutchPay) ...[
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: _myShareController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '내 부담금 (원)'),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton.icon(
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
          icon: const Icon(Icons.history),
          label: const Text('변경 이력'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final totalAmount =
                int.tryParse(_amountController.text.trim()) ??
                widget.payment.amount;
            final refundAmount = _statusMode == _PaymentStatusMode.partialRefund
                ? (int.tryParse(_refundController.text.trim()) ?? 0)
                : 0;
            final myShare = _isDutchPay
                ? (int.tryParse(_myShareController.text.trim()) ?? totalAmount)
                : null;
            widget.store.upsertPayment(
              widget.payment.copyWith(
                categoryId: _categoryId,
                activityBlockId: _activityBlockId,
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
          child: const Text('저장'),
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
  final _controller = TextEditingController(
    text: '일시,가맹점,금액,카테고리\n2026-12-12 18:30,교보문고,18500,도서',
  );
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
      final parsedDate =
          DateTime.tryParse(dateStr.replaceAll('.', '-'))?.toUtc() ??
          DateTime.now().toUtc();
      final isDup = widget.store.payments.any(
        (p) =>
            p.merchant == merchant &&
            p.amount == amount &&
            formatDateKey(p.timestampUtc.toLocal()) ==
                formatDateKey(parsedDate.toLocal()),
      );
      rows.add(
        _CsvPreviewRow(
          timestampUtc: parsedDate,
          merchant: merchant,
          amount: amount,
          categoryName: catName.isEmpty ? '기타' : catName,
          isDuplicate: isDup,
        ),
      );
    }
    return rows;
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
    return AlertDialog(
      title: const Text('명세서 CSV 업로드'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('카드/은행 명세서 CSV 내용을 붙여넣어 일괄 등록합니다.'),
              const SizedBox(height: TdaySpace.s12),
              TextField(
                controller: _controller,
                maxLines: 4,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: '일시,가맹점,금액,카테고리',
                ),
              ),
              if (preview.isNotEmpty) ...[
                const SizedBox(height: TdaySpace.s12),
                Text(
                  '미리보기 (${preview.length}건)',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: TdaySpace.s4),
                for (final r in preview.take(4))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${r.merchant} (${r.categoryName})'),
                    subtitle: Text(formatDateKey(r.timestampUtc.toLocal())),
                    trailing: Text(
                      r.isDuplicate ? '중복 제외' : formatKrw(r.amount),
                      style: Theme.of(context).textTheme.bodySmall?.tabular,
                    ),
                  ),
              ],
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('닫기'),
        ),
        FilledButton.icon(
          onPressed: _importCsv,
          icon: const Icon(Icons.upload_file),
          label: const Text('가져오기'),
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
  });

  final DateTime timestampUtc;
  final String merchant;
  final int amount;
  final String categoryName;
  final bool isDuplicate;
}

/// Dialog for creating, editing, or deleting a Subscription.
class SubscriptionEditDialog extends StatefulWidget {
  const SubscriptionEditDialog({
    super.key,
    required this.store,
    this.subscription,
  });

  final TdayStore store;
  final Subscription? subscription;

  @override
  State<SubscriptionEditDialog> createState() => _SubscriptionEditDialogState();
}

class _SubscriptionEditDialogState extends State<SubscriptionEditDialog> {
  late TextEditingController _nameCtrl;
  late TextEditingController _amountCtrl;
  late TextEditingController _dayCtrl;
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    final sub = widget.subscription;
    _nameCtrl = TextEditingController(text: sub?.name ?? '');
    _amountCtrl = TextEditingController(text: (sub?.amount ?? 0).toString());
    _dayCtrl = TextEditingController(text: (sub?.billingDay ?? 1).toString());
    _isActive = sub?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _dayCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.subscription != null;
    return AlertDialog(
      title: Text(isEdit ? '구독 수정' : '구독 추가'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: '서비스명'),
          ),
          const SizedBox(height: TdaySpace.s8),
          TextField(
            controller: _amountCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '월 결제 금액 (원)'),
          ),
          const SizedBox(height: TdaySpace.s8),
          TextField(
            controller: _dayCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '매월 결제일 (1~31)'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('활성 구독'),
            value: _isActive,
            onChanged: (v) => setState(() => _isActive = v),
          ),
        ],
      ),
      actions: [
        if (isEdit)
          TextButton(
            onPressed: () {
              widget.store.deleteSubscription(widget.subscription!.id);
              Navigator.of(context).pop();
            },
            child: Text(
              '삭제',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
            final day = (int.tryParse(_dayCtrl.text.trim()) ?? 1).clamp(1, 31);
            if (name.isEmpty || amount <= 0) return;
            final now = DateTime.now().toUtc();
            widget.store.upsertSubscription(
              Subscription(
                id:
                    widget.subscription?.id ??
                    'sub_${now.microsecondsSinceEpoch}',
                name: name,
                amount: amount,
                billingDay: day,
                categoryId: widget.subscription?.categoryId ?? 'cat_sub',
                isActive: _isActive,
                nextBillingDateUtc: DateTime.utc(now.year, now.month, day),
              ),
            );
            Navigator.of(context).pop();
          },
          child: const Text('저장'),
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
  });

  final TdayStore store;
  final String monthKey;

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
    _categoryId = cats.isNotEmpty ? cats.first.id : 'cat_food';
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
    return AlertDialog(
      title: const Text('예산 설정 / 수정'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: cats.any((c) => c.id == _categoryId)
                ? _categoryId
                : null,
            decoration: const InputDecoration(labelText: '카테고리'),
            items: cats
                .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                .toList(),
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _categoryId = v;
                final b = widget.store.budgets
                    .where(
                      (e) => e.categoryId == v && e.monthKey == widget.monthKey,
                    )
                    .firstOrNull;
                _limitCtrl.text = (b?.limitAmount ?? 300000).toString();
              });
            },
          ),
          const SizedBox(height: TdaySpace.s8),
          TextField(
            controller: _limitCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '월 목표 예산 (원)'),
          ),
        ],
      ),
      actions: [
        if (existing != null)
          TextButton(
            onPressed: () {
              widget.store.deleteBudget(existing.id);
              Navigator.of(context).pop();
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('예산 해제'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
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
          child: const Text('저장'),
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
  late DateTime _date;
  late TextEditingController _timeCtrl;
  late TextEditingController _merchantCtrl;
  late TextEditingController _amountCtrl;
  late String _categoryId;
  String? _activityId;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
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
    _timeCtrl.dispose();
    _merchantCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  void _save() {
    final merchant = _merchantCtrl.text.trim();
    final amount =
        int.tryParse(_amountCtrl.text.trim().replaceAll(',', '')) ?? 0;
    if (merchant.isEmpty || amount <= 0) return;

    final timeParts = _timeCtrl.text.trim().split(':');
    final hour = timeParts.isNotEmpty
        ? (int.tryParse(timeParts[0]) ?? 12).clamp(0, 23)
        : 12;
    final minute = timeParts.length > 1
        ? (int.tryParse(timeParts[1]) ?? 0).clamp(0, 59)
        : 0;
    final occurredAtUtc = DateTime(
      _date.year,
      _date.month,
      _date.day,
      hour,
      minute,
    ).toUtc();

    final id = 'pay_manual_${DateTime.now().microsecondsSinceEpoch}';
    widget.store.upsertPayment(
      PaymentLog(
        id: id,
        timestampUtc: occurredAtUtc,
        amount: amount,
        merchant: merchant,
        categoryId: _categoryId,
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
    final dateStr =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

    return AlertDialog(
      title: const Text('지출 추가'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(dateStr),
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                SizedBox(
                  width: 96,
                  child: TextField(
                    controller: _timeCtrl,
                    decoration: const InputDecoration(labelText: '시간 (HH:mm)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            TextField(
              controller: _merchantCtrl,
              decoration: const InputDecoration(labelText: '가맹점 / 내용'),
            ),
            const SizedBox(height: TdaySpace.s8),
            TextField(
              controller: _amountCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '금액 (원)'),
            ),
            const SizedBox(height: TdaySpace.s8),
            DropdownButtonFormField<String>(
              initialValue: cats.any((c) => c.id == _categoryId)
                  ? _categoryId
                  : null,
              decoration: const InputDecoration(labelText: '카테고리'),
              items: cats
                  .map(
                    (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _categoryId = v);
              },
            ),
            const SizedBox(height: TdaySpace.s8),
            DropdownButtonFormField<String?>(
              initialValue: _activityId,
              decoration: const InputDecoration(labelText: '연결된 일과 (선택)'),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('연결 안 함'),
                ),
                ...widget.store.activities.map(
                  (a) => DropdownMenuItem<String?>(
                    value: a.id,
                    child: Text(a.title),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _activityId = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(onPressed: _save, child: const Text('저장')),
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
    return AlertDialog(
      title: const Text('중복 결제 병합'),
      content: SizedBox(
        width: 440,
        child: _groups.isEmpty
            ? const Text('중복 의심 결제가 없습니다.')
            : ListView.separated(
                shrinkWrap: true,
                itemCount: _groups.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: TdaySpace.s8),
                itemBuilder: (context, index) {
                  final group = _groups[index];
                  final first = group.first;
                  final local = first.timestampUtc.toLocal();
                  final dateStr =
                      '${local.month}/${local.day} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
                  return Card(
                    child: ListTile(
                      title: Text('${first.merchant} (${group.length}건)'),
                      subtitle: Text('$dateStr · ${formatKrw(first.amount)}'),
                      trailing: TextButton(
                        onPressed: () => _mergeGroup(group),
                        child: const Text('1건 남기고 병합'),
                      ),
                    ),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('닫기'),
        ),
        if (_groups.isNotEmpty)
          FilledButton(onPressed: _mergeAll, child: const Text('모두 병합')),
      ],
    );
  }
}
