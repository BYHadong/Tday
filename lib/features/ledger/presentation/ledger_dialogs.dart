import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// Dialog for reviewing and approving low-confidence LLM-parsed payments.
class LowConfidenceReviewDialog extends StatelessWidget {
  const LowConfidenceReviewDialog({
    super.key,
    required this.store,
    required this.items,
  });

  final TdayStore store;
  final List<PaymentLog> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('검토 필요 결제 항목'),
      content: SizedBox(
        width: 460,
        child: items.isEmpty
            ? const Text('검토가 필요한 항목이 없습니다.')
            : ListView.separated(
                shrinkWrap: true,
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.merchant),
                    subtitle: Text(
                      '${formatKrw(item.amount)} · ${item.memo.isEmpty ? "AI 파싱 저신뢰" : item.memo}',
                      style: Theme.of(context).textTheme.bodySmall?.tabular,
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () {
                        store.upsertPayment(
                          item.copyWith(
                            lowConfidenceReview: false,
                            sourceVersion: SourceVersion.userEdited,
                          ),
                        );
                        Navigator.of(context).pop();
                      },
                      child: const Text('승인'),
                    ),
                  );
                },
              ),
      ),
      actions: [
        if (items.isNotEmpty)
          TextButton(
            onPressed: () {
              for (final item in items) {
                store.upsertPayment(
                  item.copyWith(
                    lowConfidenceReview: false,
                    sourceVersion: SourceVersion.userEdited,
                  ),
                );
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

/// Dialog for editing payment details: category, cancel/refund, Dutch-pay, and ChangeLog.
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
  late bool _isCancelled;
  late bool _isRefund;
  late bool _isDutchPay;
  late TextEditingController _amountController;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.payment.categoryId;
    _isCancelled = widget.payment.isCancelled;
    _isRefund = widget.payment.isRefund;
    _isDutchPay = widget.payment.isDutchPay;
    _amountController = TextEditingController(
      text: widget.payment.amount.toString(),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expenseCategories = widget.store.categories
        .where((c) => c.type == CategoryType.expense || c.type == CategoryType.both)
        .toList();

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
                  .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _categoryId = val);
              },
            ),
            const SizedBox(height: TdaySpace.s12),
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
                labelText: _isDutchPay ? '내 부담금 (원)' : '결제 금액 (원)',
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('결제 취소'),
              value: _isCancelled,
              onChanged: (val) => setState(() => _isCancelled = val),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('부분/전액 환불'),
              value: _isRefund,
              onChanged: (val) => setState(() => _isRefund = val),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            showModalBottomSheet<void>(
              context: context,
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
            final parsedAmount =
                int.tryParse(_amountController.text.trim()) ??
                widget.payment.amount;
            widget.store.upsertPayment(
              widget.payment.copyWith(
                categoryId: _categoryId,
                amount: parsedAmount,
                isCancelled: _isCancelled,
                isRefund: _isRefund,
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

/// Modal dialog for uploading/pasting a CSV statement and importing payments.
class CsvStatementUploadDialog extends StatefulWidget {
  const CsvStatementUploadDialog({super.key, required this.store});

  final TdayStore store;

  @override
  State<CsvStatementUploadDialog> createState() =>
      _CsvStatementUploadDialogState();
}

class _CsvStatementUploadDialogState extends State<CsvStatementUploadDialog> {
  final _controller = TextEditingController(
    text: '일시,가맹점,금액,카테고리\n2026-12-12 18:30,교보문고,18500,쇼핑',
  );
  String? _status;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _importCsv() {
    final sheet = parseCsv(_controller.text);
    if (sheet.length <= 1) {
      setState(() => _status = '가져올 데이터 행이 없습니다.');
      return;
    }
    var imported = 0;
    for (var i = 1; i < sheet.length; i++) {
      final row = sheet[i];
      if (row.length < 3) continue;
      final merchant = row[1].trim();
      final amount = int.tryParse(row[2].replaceAll(',', '').trim()) ?? 0;
      if (merchant.isEmpty || amount <= 0) continue;
      widget.store.upsertPayment(
        PaymentLog(
          id: 'csv_${DateTime.now().microsecondsSinceEpoch}_$i',
          timestampUtc: DateTime.now().toUtc(),
          amount: amount,
          merchant: merchant,
          categoryId: 'cat_food',
          sourceVersion: SourceVersion.manual,
        ),
      );
      imported++;
    }
    Navigator.of(context).pop(imported);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('명세서 CSV 업로드'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('카드/은행 명세서 CSV 내용을 붙여넣어 일괄 등록합니다.'),
            const SizedBox(height: TdaySpace.s12),
            TextField(
              controller: _controller,
              maxLines: 5,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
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
