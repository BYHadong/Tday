import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../domain/domain.dart';
import '../utils/utils.dart';

/// 3-second quick-capture modal sheet for notes or expenses.
class QuickCaptureSheet extends StatefulWidget {
  const QuickCaptureSheet({super.key, required this.onSaveNote});

  final ValueChanged<String> onSaveNote;

  @override
  State<QuickCaptureSheet> createState() => _QuickCaptureSheetState();
}

class _QuickCaptureSheetState extends State<QuickCaptureSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onSaveNote(text);
    Navigator.of(context).pop();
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
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: '예: 성수 카페에서 아메리카노 4,800원',
            ),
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

/// Bottom sheet listing recent [ChangeLog] entries with revert action.
class ChangeLogSheet extends StatelessWidget {
  const ChangeLogSheet({super.key, required this.logs, required this.onRevert});

  final List<ChangeLog> logs;
  final ValueChanged<String> onRevert;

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
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${log.entityType} · ${log.fieldName}'),
                      subtitle: Text('${log.oldValue} → ${log.newValue}'),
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
