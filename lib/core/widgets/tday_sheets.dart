import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../data/tday_store.dart';
import '../domain/domain.dart';
import '../services/quick_capture_parser.dart';
import '../utils/utils.dart';
import 'tday_authoring_card.dart';
import 'tday_date_time_picker.dart';

/// 3-second quick-capture modal sheet for notes, optional amount, mood, and receipt.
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
  final _amountController = TextEditingController();
  final Set<String> _selectedTags = {'학업/일정', '카페·간식'};
  late DateTime _targetDate;
  String? _selectedMood;
  String? _receiptPath;

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _targetDate = DateTime(base.year, base.month, base.day);
  }

  static const _quickTemplates = ['아메리카노 한 잔', '점심 식사', '지하철 이동', '저녁 산책'];
  static const _tagOptions = ['학업/일정', '카페·간식', '식비', '루틴'];

  static const _quickAmounts = [
    ('4,500원', 4500),
    ('9,000원', 9000),
    ('15,000원', 15000),
    ('30,000원', 30000),
  ];

  static const _moodOptions = [
    TdayAuthoringIconTileOption(value: '😊', label: '좋음', emoji: '😊'),
    TdayAuthoringIconTileOption(value: '😐', label: '보통', emoji: '😐'),
    TdayAuthoringIconTileOption(value: '😴', label: '피곤', emoji: '😴'),
    TdayAuthoringIconTileOption(value: '🔥', label: '집중', emoji: '🔥'),
  ];

  @override
  void dispose() {
    _controller.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _controller.clear();
      _amountController.clear();
      _selectedMood = null;
      _receiptPath = null;
      _selectedTags
        ..clear()
        ..addAll(['학업/일정', '카페·간식']);
    });
  }

  int? _parsedAmount() {
    final explicit = int.tryParse(
      _amountController.text.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    if (explicit != null && explicit > 0) return explicit;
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
        mood: _selectedMood,
        receiptPath: _receiptPath,
      );
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            count > 1 ? '$count개 시간대 일과로 분할 저장되었습니다.' : '빠른 기록이 저장되었습니다.',
          ),
        ),
      );
      return;
    }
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

    return TdayAuthoringShell(
      heroIcon: Icons.bolt_rounded,
      title: 'AI 3초 빠른 기록',
      subtitle: '자연어 한 줄 입력으로 일정·지출·루틴을 자동 분류합니다',
      leadingFooterAction: TextButton(
        onPressed: _reset,
        child: const Text('초기화'),
      ),
      submitLabel: '3초 기록 저장',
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
                keyboardType: TextInputType.multiline,
                onChanged: (_) => setState(() {}),
                decoration:
                    TdayAuthoringInputDecoration.of(
                      context,
                      hintText: '예: 00시부터 6시까지 게임하고 오후 2시까지 개발 작업, 카페 4,500원',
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
              TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '금액 (선택, 원)',
                  prefixIcon: Icons.attach_money,
                  suffixText: '원',
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: [for (final item in _quickAmounts) item.$1],
                onTap: (label) {
                  final match = _quickAmounts.firstWhere((e) => e.$1 == label);
                  setState(() => _amountController.text = match.$2.toString());
                },
              ),
              const SizedBox(height: TdaySpace.s12),
              Text(
                multiParse.slots.isNotEmpty
                    ? 'AI 실시간 파싱 결과 (${multiParse.slots.length}개 구간 분할)'
                    : 'AI 실시간 파싱 결과',
                style: tt.labelSmall?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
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
                            badgeLabel: slot.categoryLabel,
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
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 420;
                    final scheduleCard = _QuickParsePreviewCard(
                      accentColor: cs.tertiary,
                      bgColor: tday.lavender.withValues(alpha: 0.35),
                      borderColor: cs.tertiary.withValues(alpha: 0.35),
                      badgeBg: tday.lavender,
                      badgeFg: tday.onPastel,
                      badgeLabel: _controller.text.trim().isEmpty ? '메모' : '예정',
                      title: scheduleTitle,
                      subtitle: '로컬 일정 · 메모 자동 분류',
                    );
                    final expenseCard = _QuickParsePreviewCard(
                      accentColor: cs.secondary,
                      bgColor: tday.mint.withValues(alpha: 0.35),
                      borderColor: cs.secondary.withValues(alpha: 0.35),
                      badgeBg: tday.mint,
                      badgeFg: tday.onPastel,
                      badgeLabel: '지출',
                      title: parsedAmt != null
                          ? formatKrw(parsedAmt)
                          : '금액 자동 감지',
                      subtitle: _receiptPath != null
                          ? '영수증 첨부됨'
                          : '오늘 지출 자동 반영',
                      isTabularTitle: true,
                      onTap: () => setState(
                        () => _receiptPath = _receiptPath == null
                            ? 'local://receipt_${DateTime.now().millisecondsSinceEpoch}.jpg'
                            : null,
                      ),
                    );
                    if (isNarrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          scheduleCard,
                          const SizedBox(height: TdaySpace.s8),
                          expenseCard,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: scheduleCard),
                        const SizedBox(width: TdaySpace.s8),
                        Expanded(child: expenseCard),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '자동 분류 카테고리 & 신뢰도',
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
              const SizedBox(height: TdaySpace.s12),
              TdayAuthoringIconTileRow<String>(
                options: _moodOptions,
                selected: _selectedMood,
                onSelected: (mood) => setState(
                  () => _selectedMood = _selectedMood == mood ? null : mood,
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              const TdayAiConfidenceShieldBar(label: '로컬 LLM 신뢰도', percent: 96),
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
    this.isTabularTitle = false,
    this.onTap,
  });

  final Color accentColor;
  final Color bgColor;
  final Color borderColor;
  final Color badgeBg;
  final Color badgeFg;
  final String badgeLabel;
  final String title;
  final String subtitle;
  final bool isTabularTitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.lg),
      child: Container(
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
                        style:
                            (isTabularTitle
                                    ? tt.titleSmall?.tabular
                                    : tt.titleSmall)
                                ?.copyWith(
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
