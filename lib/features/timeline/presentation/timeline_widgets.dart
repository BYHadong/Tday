import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// Card for a single minute-granular [ActivityBlock] with 1:N payment tags.
class TimelineBlockCard extends StatelessWidget {
  const TimelineBlockCard({
    super.key,
    required this.block,
    required this.selectedDayStart,
    required this.category,
    required this.payments,
    required this.onTap,
    required this.onAcceptPayment,
    this.onAdjustEndMinutes,
    this.hasOverlap = false,
  });

  final ActivityBlock block;
  final DateTime selectedDayStart;
  final Category? category;
  final List<PaymentLog> payments;
  final VoidCallback onTap;
  final ValueChanged<PaymentLog> onAcceptPayment;
  final ValueChanged<int>? onAdjustEndMinutes;
  final bool hasOverlap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final split = splitActivityByDay(block, useLocal: true);
    final dayMinutes = split[selectedDayStart] ?? block.durationMinutes;
    final localStart = block.startUtc.toLocal();
    final localEnd = block.endUtc.toLocal();
    final selectedDay = DateTime(
      selectedDayStart.year,
      selectedDayStart.month,
      selectedDayStart.day,
    );
    final startDay = DateTime(
      localStart.year,
      localStart.month,
      localStart.day,
    );
    final endDay = DateTime(localEnd.year, localEnd.month, localEnd.day);
    final crosses = block.crossesLocalMidnight;
    final isFromPrevDay = crosses && startDay.isBefore(selectedDay);
    final isToNextDay = crosses && endDay.isAfter(selectedDay);
    final timeLabel = isFromPrevDay
        ? '전일 ${_hhmm(localStart)} ~ ${_hhmm(localEnd)}'
        : isToNextDay
        ? '${_hhmm(localStart)} ~ 익일 ${_hhmm(localEnd)}'
        : '${_hhmm(localStart)}~${_hhmm(localEnd)}';
    final durationLabel = crosses
        ? '오늘 ${formatDurationMinutes(dayMinutes)} (총 ${formatDurationMinutes(block.durationMinutes)})'
        : formatDurationMinutes(dayMinutes);

    return DragTarget<PaymentLog>(
      onAcceptWithDetails: (details) => onAcceptPayment(details.data),
      builder: (context, candidateData, _) {
        final isTargeted = candidateData.isNotEmpty;
        return Card(
          color: isTargeted ? cs.primaryContainer : null,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(TdayRadius.md),
            child: Padding(
              padding: const EdgeInsets.all(TdaySpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: TdaySpace.s8,
                    runSpacing: TdaySpace.s4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        timeLabel,
                        style: tt.labelLarge?.tabular.copyWith(
                          color: cs.primary,
                        ),
                      ),
                      Text(
                        durationLabel,
                        style: tt.labelSmall?.tabular.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (onAdjustEndMinutes != null) ...[
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: '-15분',
                          onPressed: () => onAdjustEndMinutes!(-15),
                          icon: const Icon(
                            Icons.remove_circle_outline,
                            size: 16,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: '+15분',
                          onPressed: () => onAdjustEndMinutes!(15),
                          icon: const Icon(Icons.add_circle_outline, size: 16),
                        ),
                      ],
                      if (crosses)
                        _StatusPill(
                          label: isFromPrevDay ? '전일 연결' : '익일 연결',
                          bg: cs.tertiaryContainer,
                          fg: cs.onTertiaryContainer,
                        ),
                      if (hasOverlap)
                        _StatusPill(
                          label: '시간 겹침',
                          bg: cs.errorContainer,
                          fg: cs.onErrorContainer,
                        ),
                      _SourceBadge(sourceVersion: block.sourceVersion),
                    ],
                  ),
                  const SizedBox(height: TdaySpace.s8),
                  Row(
                    children: [
                      Expanded(child: Text(block.title, style: tt.titleMedium)),
                      if (category != null)
                        TdayCategoryChip(category: category!),
                    ],
                  ),
                  if (block.note.isNotEmpty) ...[
                    const SizedBox(height: TdaySpace.s4),
                    Text(
                      block.note,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (payments.isNotEmpty) ...[
                    const SizedBox(height: TdaySpace.s8),
                    Wrap(
                      spacing: TdaySpace.s8,
                      runSpacing: TdaySpace.s4,
                      children: [
                        for (final p in payments)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.receipt_long, size: 16),
                            label: Text(
                              '${p.merchant} ${formatKrw(p.amount)}',
                              style: tt.labelSmall?.tabular,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.sourceVersion});

  final SourceVersion sourceVersion;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (sourceVersion == SourceVersion.aiDraft) {
      return TdayAiBadge(sourceVersion: sourceVersion);
    }
    if (sourceVersion == SourceVersion.userEdited) {
      return _StatusPill(
        label: '수정됨',
        bg: cs.secondaryContainer,
        fg: cs.onSecondaryContainer,
      );
    }
    return const SizedBox.shrink();
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: TdaySpace.s4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TdayRadius.full),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }
}

/// Tray of unlinked payment notifications that can be dragged or tapped to link.
class NotificationLinkTray extends StatelessWidget {
  const NotificationLinkTray({
    super.key,
    required this.unlinkedPayments,
    required this.onTapLink,
    required this.onAddManualPayment,
  });

  final List<PaymentLog> unlinkedPayments;
  final ValueChanged<PaymentLog> onTapLink;
  final VoidCallback onAddManualPayment;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '수집된 결제 알림 (${unlinkedPayments.length}건)',
                style: tt.titleSmall?.tabular,
              ),
            ),
            TextButton.icon(
              onPressed: onAddManualPayment,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('수동 지출 추가'),
            ),
          ],
        ),
        const SizedBox(height: TdaySpace.s8),
        if (unlinkedPayments.isEmpty)
          Text(
            '연결 대기 중인 알림이 없습니다.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          )
        else
          for (final payment in unlinkedPayments)
            Draggable<PaymentLog>(
              data: payment,
              feedback: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(TdayRadius.sm),
                child: Padding(
                  padding: const EdgeInsets.all(TdaySpace.s8),
                  child: Text(
                    '${payment.merchant} ${formatKrw(payment.amount)}',
                    style: tt.labelLarge?.tabular,
                  ),
                ),
              ),
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.drag_indicator),
                title: Text(payment.merchant),
                subtitle: Text(
                  '${_hhmm(payment.timestampUtc.toLocal())} · ${formatKrw(payment.amount)}',
                  style: tt.bodySmall?.tabular,
                ),
                trailing: FilledButton.tonal(
                  onPressed: () => onTapLink(payment),
                  child: const Text('연결'),
                ),
              ),
            ),
      ],
    );
  }

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

/// Dialog for listing, creating, deleting, and applying routine templates.
class RoutineTemplateDialog extends StatefulWidget {
  const RoutineTemplateDialog({
    super.key,
    required this.templates,
    required this.defaultCategoryId,
    required this.onApplyTemplate,
    required this.onCreateTemplate,
    required this.onDeleteTemplate,
    this.categories = const [],
  });

  final List<RoutineTemplate> templates;
  final String defaultCategoryId;
  final ValueChanged<RoutineTemplate> onApplyTemplate;
  final ValueChanged<RoutineTemplate> onCreateTemplate;
  final ValueChanged<String> onDeleteTemplate;
  final List<Category> categories;

  @override
  State<RoutineTemplateDialog> createState() => _RoutineTemplateDialogState();
}

class _RoutineTemplateDialogState extends State<RoutineTemplateDialog> {
  final _nameController = TextEditingController();
  final _startTimeController = TextEditingController(text: '09:00');
  final _durationController = TextEditingController(text: '60');
  late String _categoryId = widget.defaultCategoryId;

  @override
  void dispose() {
    _nameController.dispose();
    _startTimeController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  int _parseStartMinutes(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length == 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
        return h * 60 + m;
      }
    }
    return 9 * 60;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('루틴 템플릿'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final tpl in widget.templates)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tpl.title),
                  subtitle: Text(
                    tpl.blocks.isEmpty
                        ? '${tpl.defaultDurationMinutes}분'
                        : '${tpl.blocks.length}개 블록',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    tooltip: '템플릿 삭제',
                    onPressed: () {
                      widget.onDeleteTemplate(tpl.id);
                      Navigator.of(context).pop();
                    },
                  ),
                  onTap: () {
                    widget.onApplyTemplate(tpl);
                    Navigator.of(context).pop();
                  },
                ),
              const Divider(),
              if (widget.categories.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue:
                      widget.categories.any((c) => c.id == _categoryId)
                      ? _categoryId
                      : widget.categories.first.id,
                  decoration: const InputDecoration(
                    labelText: '카테고리',
                    isDense: true,
                  ),
                  items: widget.categories
                      .map(
                        (c) =>
                            DropdownMenuItem(value: c.id, child: Text(c.name)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _categoryId = v);
                  },
                ),
                const SizedBox(height: TdaySpace.s8),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _startTimeController,
                      decoration: const InputDecoration(
                        labelText: '시작 (HH:mm)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TextField(
                      controller: _durationController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '시간 (분)',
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
                    child: TextField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        hintText: '새 템플릿 이름',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  FilledButton.tonal(
                    onPressed: () {
                      final title = _nameController.text.trim();
                      if (title.isEmpty) return;
                      final startMin = _parseStartMinutes(
                        _startTimeController.text,
                      );
                      final duration =
                          (int.tryParse(_durationController.text.trim()) ?? 60)
                              .clamp(1, 1440);
                      widget.onCreateTemplate(
                        RoutineTemplate(
                          id: 'tpl_${DateTime.now().millisecondsSinceEpoch}',
                          title: title,
                          categoryId: _categoryId,
                          preferredStartMinuteOfDay: startMin,
                          defaultDurationMinutes: duration,
                        ),
                      );
                      Navigator.of(context).pop();
                    },
                    child: const Text('추가'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('닫기'),
        ),
      ],
    );
  }
}
