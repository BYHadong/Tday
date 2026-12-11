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
  });

  final ActivityBlock block;
  final DateTime selectedDayStart;
  final Category? category;
  final List<PaymentLog> payments;
  final VoidCallback onTap;
  final ValueChanged<PaymentLog> onAcceptPayment;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final split = splitActivityByDay(block, useLocal: true);
    final dayMinutes = split[selectedDayStart] ?? block.durationMinutes;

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
                  Row(
                    children: [
                      Text(
                        '${_hhmm(block.startUtc.toLocal())}~${_hhmm(block.endUtc.toLocal())}',
                        style: tt.labelLarge?.tabular.copyWith(
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      Text(
                        formatDurationMinutes(dayMinutes),
                        style: tt.labelSmall?.tabular.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      if (block.crossesMidnight)
                        Padding(
                          padding: const EdgeInsets.only(right: TdaySpace.s4),
                          child: _StatusPill(
                            label: '자정연결',
                            bg: cs.tertiaryContainer,
                            fg: cs.onTertiaryContainer,
                          ),
                        ),
                      _SourceBadge(sourceVersion: block.sourceVersion),
                    ],
                  ),
                  const SizedBox(height: TdaySpace.s8),
                  Row(
                    children: [
                      Expanded(child: Text(block.title, style: tt.titleMedium)),
                      if (category != null) TdayCategoryChip(category: category!),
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
                  formatKrw(payment.amount),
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
}

/// Dialog for applying or saving routine templates.
class RoutineTemplateDialog extends StatelessWidget {
  const RoutineTemplateDialog({
    super.key,
    required this.onApplyTemplate,
  });

  final ValueChanged<String> onApplyTemplate;

  static const _templates = [
    ('평일 집중 루틴', '09:00~12:00 오전 집중 업무 / 12:00~13:00 점심'),
    ('주말 휴식 루틴', '10:00~11:30 브런치 / 14:00~16:00 산책'),
  ];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('루틴 템플릿'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (name, desc) in _templates)
            ListTile(
              title: Text(name),
              subtitle: Text(desc),
              onTap: () {
                onApplyTemplate(name);
                Navigator.of(context).pop();
              },
            ),
        ],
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
