import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../data/tday_store.dart';
import '../domain/domain.dart';
import '../services/quick_capture_parser.dart';
import '../utils/utils.dart';
import 'tday_authoring_card.dart';
import 'tday_date_time_picker.dart';
import 'tday_snackbar.dart';

/// 3-second quick-capture modal sheet for notes and real payment notification linking.
class QuickCaptureSheet extends StatefulWidget {
  const QuickCaptureSheet({
    super.key,
    required this.onSaveNote,
    this.onSaveRichNote,
    this.initialDate,
    this.store,
  });

  final ValueChanged<String> onSaveNote;
  final void Function(
    String content, {
    int? amount,
    String? mood,
    String? receiptPath,
  })?
  onSaveRichNote;
  final DateTime? initialDate;
  final TdayStore? store;

  @override
  State<QuickCaptureSheet> createState() => _QuickCaptureSheetState();
}

class _QuickCaptureSheetState extends State<QuickCaptureSheet> {
  final _controller = TextEditingController();
  final Set<String> _selectedTags = {'학업/일정', '카페·간식'};
  final Set<String> _linkedPaymentIds = {};
  late DateTime _targetDate;

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _targetDate = DateTime(base.year, base.month, base.day);
  }

  static const _quickTemplates = ['아메리카노 한 잔', '점심 식사', '지하철 이동', '저녁 산책'];
  static const _tagOptions = ['학업/일정', '카페·간식', '식비', '루틴'];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _controller.clear();
      _linkedPaymentIds.clear();
      _selectedTags
        ..clear()
        ..addAll(['학업/일정', '카페·간식']);
    });
  }

  List<PaymentLog> _unlinkedPayments() {
    final store = widget.store;
    if (store == null) return const [];
    return store.payments
        .where(
          (p) =>
              !p.isDeleted && p.activityBlockId == null && !p.skipActivityLink,
        )
        .toList();
  }

  int? _parsedAmount() {
    final match = RegExp(r'([0-9,]+)\s*원').firstMatch(_controller.text);
    if (match == null) return null;
    return int.tryParse(match.group(1)!.replaceAll(',', ''));
  }

  String _parsedScheduleTitle() {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return '예정 · 활동 자동 감지';
    final cleaned = raw.replaceAll(RegExp(r'[0-9,]+\s*원'), '').trim();
    if (cleaned.isEmpty) return raw;
    return cleaned.length > 24 ? '${cleaned.substring(0, 24)}…' : cleaned;
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final amount = _parsedAmount();
    if (widget.store != null) {
      final count = QuickCaptureParser.commitToStore(
        widget.store!,
        rawText: text,
        targetDate: _targetDate,
        explicitAmount: amount,
        linkedPaymentIds: _linkedPaymentIds.toList(),
      );
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showTdayMessengerSnackBar(
        messenger,
        message: count > 1 ? '$count개 시간대 일과로 분할 저장되었습니다.' : '빠른 기록이 저장되었습니다.',
      );
      return;
    }
    if (widget.onSaveRichNote != null) {
      widget.onSaveRichNote!(text, amount: amount);
    } else {
      widget.onSaveNote(text);
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    showTdayMessengerSnackBar(messenger, message: '빠른 기록이 저장되었습니다.');
  }

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final parsedAmt = _parsedAmount();
    final scheduleTitle = _parsedScheduleTitle();
    final multiParse = QuickCaptureParser.parse(
      _controller.text,
      targetDate: _targetDate,
      explicitAmountOverride: parsedAmt,
    );
    final unlinkedPayments = _unlinkedPayments();

    return TdayAuthoringShell(
      heroIcon: Icons.bolt_rounded,
      title: 'AI 3초 빠른 기록',
      subtitle: '자연어 한 줄 입력으로 타임라인 일과와 결제 알림을 자동 연결합니다',
      leadingFooterAction: TextButton(
        onPressed: _reset,
        child: const Text('초기화'),
      ),
      submitLabel: multiParse.slots.length > 1
          ? '${multiParse.slots.length}개 타임라인 저장'
          : '3초 기록 저장',
      onSubmit: _submit,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.edit_note_outlined,
          title: '무엇을 기록할까요?',
          badgeText: '✨ 실시간 엔티티 추출',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdayDatePickerField(
                key: const ValueKey('quick_capture_date_field'),
                label: '기록 날짜',
                date: _targetDate,
                onChanged: (d) => setState(() => _targetDate = d),
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: _controller,
                autofocus: true,
                minLines: 2,
                maxLines: null,
                maxLength: 300,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                keyboardType: TextInputType.multiline,
                onChanged: (_) => setState(() {}),
                decoration:
                    TdayAuthoringInputDecoration.of(
                      context,
                      hintText: '예: 00시부터 6시까지 게임하고 오후 2시까지 개발 작업',
                      prefixIcon: Icons.auto_awesome,
                    ).copyWith(
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(TdayRadius.lg),
                        borderSide: BorderSide(color: cs.primary, width: 1.5),
                      ),
                    ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: _quickTemplates,
                onTap: (tpl) {
                  setState(() {
                    _controller.text = tpl;
                    _controller.selection = TextSelection.collapsed(
                      offset: tpl.length,
                    );
                  });
                },
              ),
              const SizedBox(height: TdaySpace.s12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      multiParse.slots.isNotEmpty
                          ? 'AI 실시간 파싱 결과'
                          : 'AI 실시간 파싱 결과',
                      style: tt.labelSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (multiParse.slots.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TdaySpace.s8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                      ),
                      child: Text(
                        '총 ${multiParse.slots.length}개 타임라인 생성 예정',
                        style: tt.labelSmall?.copyWith(
                          color: cs.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              if (multiParse.slots.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < multiParse.slots.length; i++) ...[
                      if (i > 0) const SizedBox(height: TdaySpace.s8),
                      Builder(
                        builder: (context) {
                          final slot = multiParse.slots[i];
                          final rangeText = slot.crossesMidnight
                              ? '${_hhmm(slot.startLocal)} ~ 익일 ${_hhmm(slot.endLocal)}'
                              : '${_hhmm(slot.startLocal)} ~ ${_hhmm(slot.endLocal)}';
                          return _QuickParsePreviewCard(
                            accentColor: cs.primary,
                            bgColor: tday.sky.withValues(alpha: 0.35),
                            borderColor: cs.primary.withValues(alpha: 0.35),
                            badgeBg: tday.sky,
                            badgeFg: tday.onPastel,
                            badgeLabel: '#${i + 1} · ${slot.categoryLabel}',
                            title: slot.title,
                            subtitle: slot.amount != null
                                ? '$rangeText · ${formatKrw(slot.amount!)}'
                                : rangeText,
                          );
                        },
                      ),
                    ],
                  ],
                )
              else
                _QuickParsePreviewCard(
                  accentColor: cs.tertiary,
                  bgColor: tday.lavender.withValues(alpha: 0.35),
                  borderColor: cs.tertiary.withValues(alpha: 0.35),
                  badgeBg: tday.lavender,
                  badgeFg: tday.onPastel,
                  badgeLabel: _controller.text.trim().isEmpty ? '메모' : '예정',
                  title: scheduleTitle,
                  subtitle: parsedAmt != null
                      ? '로컬 일정 · ${formatKrw(parsedAmt)} 자동 감지'
                      : '로컬 일정 · 메모 자동 분류',
                ),
            ],
          ),
        ),
        if (unlinkedPayments.isNotEmpty)
          TdayAuthoringSectionCard(
            icon: Icons.receipt_long_outlined,
            title: '연결할 결제 알림 선택',
            badgeText: '${_linkedPaymentIds.length}건 선택됨',
            child: Column(
              children: [
                for (final p in unlinkedPayments)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _linkedPaymentIds.contains(p.id),
                    title: Text(
                      p.merchant,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${_hhmm(p.timestampUtc.toLocal())} · ${formatKrw(p.amount)}',
                      style: tt.labelSmall?.tabular,
                    ),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _linkedPaymentIds.add(p.id);
                        } else {
                          _linkedPaymentIds.remove(p.id);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '자동 분류 카테고리',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s8,
                children: [
                  for (final tag in _tagOptions)
                    FilterChip(
                      label: Text(
                        _selectedTags.contains(tag) ? '✓ $tag' : tag,
                        style: tt.labelSmall?.copyWith(
                          color: _selectedTags.contains(tag)
                              ? tday.authoringAccentFg
                              : tday.authoringCardMutedFg,
                          fontWeight: _selectedTags.contains(tag)
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      selected: _selectedTags.contains(tag),
                      showCheckmark: false,
                      selectedColor: tday.authoringAccentBg,
                      side: BorderSide(
                        color: _selectedTags.contains(tag)
                            ? cs.primary
                            : tday.authoringCardBorder,
                      ),
                      shape: const StadiumBorder(),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedTags.add(tag);
                          } else {
                            _selectedTags.remove(tag);
                          }
                        });
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuickParsePreviewCard extends StatelessWidget {
  const _QuickParsePreviewCard({
    required this.accentColor,
    required this.bgColor,
    required this.borderColor,
    required this.badgeBg,
    required this.badgeFg,
    required this.badgeLabel,
    required this.title,
    required this.subtitle,
  });

  final Color accentColor;
  final Color bgColor;
  final Color borderColor;
  final Color badgeBg;
  final Color badgeFg;
  final String badgeLabel;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accentColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(TdaySpace.s12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                      ),
                      child: Text(
                        badgeLabel,
                        style: tt.labelSmall?.copyWith(
                          color: badgeFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.titleSmall?.tabular.copyWith(
                        color: tday.authoringCardFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(
                        color: tday.authoringCardMutedFg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
    'TodoSchedule' => '할일·루틴',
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
