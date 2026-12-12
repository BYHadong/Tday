import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../domain/domain.dart';
import '../utils/utils.dart';

/// 3-second quick-capture modal sheet for notes, optional amount, mood, and receipt.
class QuickCaptureSheet extends StatefulWidget {
  const QuickCaptureSheet({
    super.key,
    required this.onSaveNote,
    this.onSaveRichNote,
  });

  final ValueChanged<String> onSaveNote;
  final void Function(
    String content, {
    int? amount,
    String? mood,
    String? receiptPath,
  })?
  onSaveRichNote;

  @override
  State<QuickCaptureSheet> createState() => _QuickCaptureSheetState();
}

class _QuickCaptureSheetState extends State<QuickCaptureSheet> {
  final _controller = TextEditingController();
  final _amountController = TextEditingController();
  String? _selectedMood;
  String? _receiptPath;

  static const _moods = ['😊', '😐', '😴', '🔥'];

  @override
  void dispose() {
    _controller.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final amount = int.tryParse(
      _amountController.text.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    if (widget.onSaveRichNote != null) {
      widget.onSaveRichNote!(
        text,
        amount: amount,
        mood: _selectedMood,
        receiptPath: _receiptPath,
      );
    } else {
      widget.onSaveNote(text);
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    messenger?.showSnackBar(const SnackBar(content: Text('빠른 기록이 저장되었습니다.')));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: TdaySpace.s24,
        right: TdaySpace.s24,
        top: TdaySpace.s24,
        bottom: MediaQuery.viewInsetsOf(context).bottom + TdaySpace.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('3초 빠른 기록', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: TdaySpace.s12),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              hintText: '예: 성수 카페에서 아메리카노 4,800원',
            ),
          ),
          const SizedBox(height: TdaySpace.s8),
          TextField(
            controller: _amountController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(hintText: '금액 (선택, 원)'),
          ),
          const SizedBox(height: TdaySpace.s8),
          Wrap(
            spacing: TdaySpace.s8,
            children: [
              for (final mood in _moods)
                ChoiceChip(
                  label: Text(mood),
                  selected: _selectedMood == mood,
                  onSelected: (sel) =>
                      setState(() => _selectedMood = sel ? mood : null),
                ),
              ActionChip(
                avatar: const Icon(Icons.receipt_long_outlined, size: 18),
                label: Text(_receiptPath == null ? '영수증 첨부' : '영수증 첨부됨'),
                onPressed: () => setState(
                  () => _receiptPath =
                      'local://receipt_${DateTime.now().millisecondsSinceEpoch}.jpg',
                ),
              ),
            ],
          ),
          const SizedBox(height: TdaySpace.s16),
          FilledButton(onPressed: _submit, child: const Text('저장')),
        ],
      ),
    );
  }
}

/// Dialog for reviewing and merging duplicate payment records.
class DuplicateMergeDialog extends StatelessWidget {
  const DuplicateMergeDialog({
    super.key,
    required this.duplicates,
    required this.onMerge,
  });

  final List<PaymentLog> duplicates;
  final VoidCallback onMerge;

  @override
  Widget build(BuildContext context) {
    final first = duplicates.isNotEmpty ? duplicates.first : null;
    return AlertDialog(
      title: const Text('중복 결제 병합'),
      content: Text(
        first == null
            ? '중복 항목이 없습니다.'
            : '${first.merchant} (${formatKrw(first.amount)}) 항목 ${duplicates.length}건을 하나로 병합할까요?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            onMerge();
            Navigator.of(context).pop();
          },
          child: const Text('병합'),
        ),
      ],
    );
  }
}

/// Bottom sheet listing recent [ChangeLog] entries with user-friendly Korean labels.
class ChangeLogSheet extends StatelessWidget {
  const ChangeLogSheet({super.key, required this.logs, required this.onRevert});

  final List<ChangeLog> logs;
  final ValueChanged<String> onRevert;

  String _entityLabel(String entityType) => switch (entityType) {
    'ActivityBlock' => '활동 블록',
    'PaymentLog' => '지출 내역',
    'TodoSchedule' => '할일·습관',
    _ => entityType,
  };

  String _fieldLabel(String fieldName) => switch (fieldName) {
    'isDeleted' => '삭제 상태',
    'title' => '제목',
    'amount' => '금액',
    _ => fieldName,
  };

  String _valueLabel(String fieldName, String value) {
    if (fieldName == 'isDeleted') {
      return value == 'true' ? '삭제됨' : '활성';
    }
    return value;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('변경 이력', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: TdaySpace.s12),
            if (logs.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: TdaySpace.s16),
                child: Text('변경 이력이 없습니다.'),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: logs.length,
                  itemBuilder: (context, index) {
                    final log = logs[index];
                    final oldText = _valueLabel(log.fieldName, log.oldValue);
                    final newText = _valueLabel(log.fieldName, log.newValue);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${_entityLabel(log.entityType)} · ${_fieldLabel(log.fieldName)}',
                      ),
                      subtitle: Text('$oldText → $newText'),
                      trailing: TextButton(
                        onPressed: () => onRevert(log.id),
                        child: const Text('되돌리기'),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
