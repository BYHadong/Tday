import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// PC (`>= 1024`) ReactBits `timeline-2` 4-column horizontal daily flow card.
class DesktopTimeline2Card extends StatelessWidget {
  const DesktopTimeline2Card({
    super.key,
    required this.blocks,
    required this.payments,
    required this.categoriesById,
    required this.selectedDayStart,
    required this.nowLocal,
    required this.hasOverlap,
    required this.onTapBlock,
    required this.onLinkPayment,
    required this.onAdjustEndMinutes,
    required this.onAddBlock,
    this.newestFirst = true,
    this.onToggleSort,
    this.onEditPayment,
    this.onDeletePayment,
  });

  final List<ActivityBlock> blocks;
  final List<PaymentLog> payments;
  final Map<String, Category> categoriesById;
  final DateTime selectedDayStart;
  final DateTime nowLocal;
  final bool Function(ActivityBlock block) hasOverlap;
  final ValueChanged<ActivityBlock> onTapBlock;
  final void Function(PaymentLog payment, ActivityBlock block) onLinkPayment;
  final void Function(ActivityBlock block, int deltaMinutes) onAdjustEndMinutes;
  final VoidCallback onAddBlock;
  final bool newestFirst;
  final VoidCallback? onToggleSort;
  final ValueChanged<PaymentLog>? onEditPayment;
  final ValueChanged<PaymentLog>? onDeletePayment;

  static const _periods = [
    (label: '오전', range: '07:00–12:00', startMin: 0, endMin: 12 * 60),
    (label: '오후', range: '12:00–17:00', startMin: 12 * 60, endMin: 17 * 60),
    (label: '저녁', range: '17:00–21:00', startMin: 17 * 60, endMin: 21 * 60),
    (label: '야간', range: '21:00–24:00', startMin: 21 * 60, endMin: 24 * 60),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final totalMinutes = blocks.fold<int>(
      0,
      (sum, b) =>
          sum +
          (splitActivityByDay(b, useLocal: true)[selectedDayStart] ??
              b.durationMinutes),
    );
    final linkedSpend = payments
        .where(
          (p) => !p.isCancelled && blocks.any((b) => b.id == p.activityBlockId),
        )
        .fold<int>(0, (sum, p) => sum + p.effectiveAmount);

    final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final isToday = selectedDayStart == todayStart;
    final progressRatio = isToday
        ? ((nowLocal.hour * 60 + nowLocal.minute) / (24 * 60)).clamp(0.0, 1.0)
        : (selectedDayStart.isBefore(todayStart) ? 1.0 : 0.0);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
        side: BorderSide(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '오늘의 일과 타임라인 — 시간의 흐름과 집중도.',
                        style: tt.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: TdaySpace.s4),
                      Text(
                        '총 ${blocks.length}개 일과 · 활동 ${formatDurationMinutes(totalMinutes)} · 연결 지출 ${formatKrw(linkedSpend)}',
                        style: tt.bodySmall?.tabular.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: onAddBlock,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('일과 블록 작성'),
                ),
                if (onToggleSort != null) ...[
                  const SizedBox(width: TdaySpace.s8),
                  TextButton.icon(
                    key: const ValueKey('timeline_sort_toggle_desktop'),
                    onPressed: onToggleSort,
                    icon: Icon(
                      newestFirst ? Icons.south_rounded : Icons.north_rounded,
                      size: 16,
                    ),
                    label: Text(newestFirst ? '최신순' : '시간순'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: TdaySpace.s16),
            _Timeline2Spine(
              progressRatio: progressRatio,
              isToday: isToday,
              nowLocal: nowLocal,
            ),
            const SizedBox(height: TdaySpace.s12),
            if (blocks.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: TdaySpace.s12),
                child: Text(
                  '이 날의 일과가 없습니다',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < _periods.length; i++) ...[
                  if (i > 0) const SizedBox(width: TdaySpace.s12),
                  Expanded(
                    child: _Timeline2Column(
                      label: _periods[i].label,
                      range: _periods[i].range,
                      blocks: _blocksInRange(
                        _periods[i].startMin,
                        _periods[i].endMin,
                      ),
                      payments: payments,
                      categoriesById: categoriesById,
                      selectedDayStart: selectedDayStart,
                      hasOverlap: hasOverlap,
                      onTapBlock: onTapBlock,
                      onLinkPayment: onLinkPayment,
                      onAdjustEndMinutes: onAdjustEndMinutes,
                      onEditPayment: onEditPayment,
                      onDeletePayment: onDeletePayment,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<ActivityBlock> _blocksInRange(int startMin, int endMin) {
    return blocks.where((b) {
      final s = b.startUtc.toLocal();
      final m = s.isBefore(selectedDayStart) ? 0 : s.hour * 60 + s.minute;
      return m >= startMin && m < endMin;
    }).toList();
  }
}

class _Timeline2Spine extends StatelessWidget {
  const _Timeline2Spine({
    required this.progressRatio,
    required this.isToday,
    required this.nowLocal,
  });

  final double progressRatio;
  final bool isToday;
  final DateTime nowLocal;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final hh = nowLocal.hour.toString().padLeft(2, '0');
    final mm = nowLocal.minute.toString().padLeft(2, '0');

    return SizedBox(
      height: 28,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final markerX = (w * progressRatio).clamp(12.0, w - 12.0);
          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(height: 2, width: w, color: cs.outlineVariant),
              Container(height: 3, width: w * progressRatio, color: cs.primary),
              for (var i = 0; i < 4; i++)
                Positioned(
                  left: (w * (i / 4)).clamp(0.0, w - 10.0),
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: (i / 4) <= progressRatio
                          ? cs.primary
                          : cs.surfaceContainerLowest,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: (i / 4) <= progressRatio
                            ? cs.primary
                            : cs.outlineVariant,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              if (isToday)
                Positioned(
                  left: (markerX - 38).clamp(0.0, w - 80.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: cs.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(TdayRadius.full),
                          border: Border.all(color: cs.primary),
                        ),
                        child: Text(
                          '현재 $hh:$mm',
                          style: tt.labelSmall?.tabular.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Timeline2Column extends StatelessWidget {
  const _Timeline2Column({
    required this.label,
    required this.range,
    required this.blocks,
    required this.payments,
    required this.categoriesById,
    required this.selectedDayStart,
    required this.hasOverlap,
    required this.onTapBlock,
    required this.onLinkPayment,
    required this.onAdjustEndMinutes,
    this.onEditPayment,
    this.onDeletePayment,
  });

  final String label;
  final String range;
  final List<ActivityBlock> blocks;
  final List<PaymentLog> payments;
  final Map<String, Category> categoriesById;
  final DateTime selectedDayStart;
  final bool Function(ActivityBlock block) hasOverlap;
  final ValueChanged<ActivityBlock> onTapBlock;
  final void Function(PaymentLog payment, ActivityBlock block) onLinkPayment;
  final void Function(ActivityBlock block, int deltaMinutes) onAdjustEndMinutes;
  final ValueChanged<PaymentLog>? onEditPayment;
  final ValueChanged<PaymentLog>? onDeletePayment;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              label,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: TdaySpace.s4),
            Expanded(
              child: Text(
                range,
                style: tt.labelSmall?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: TdaySpace.s8),
        if (blocks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
            child: Text(
              '기록 없음',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          )
        else
          for (final block in blocks)
            _Timeline2BlockItem(
              block: block,
              category: categoriesById[block.categoryId],
              payments: payments
                  .where((p) => p.activityBlockId == block.id)
                  .toList(),
              selectedDayStart: selectedDayStart,
              hasOverlap: hasOverlap(block),
              onTap: () => onTapBlock(block),
              onAcceptPayment: (p) => onLinkPayment(p, block),
              onAdjustEndMinutes: (d) => onAdjustEndMinutes(block, d),
              onEditPayment: onEditPayment,
              onDeletePayment: onDeletePayment,
            ),
      ],
    );
  }
}

class _Timeline2BlockItem extends StatelessWidget {
  const _Timeline2BlockItem({
    required this.block,
    required this.category,
    required this.payments,
    required this.selectedDayStart,
    required this.hasOverlap,
    required this.onTap,
    required this.onAcceptPayment,
    required this.onAdjustEndMinutes,
    this.onEditPayment,
    this.onDeletePayment,
  });

  final ActivityBlock block;
  final Category? category;
  final List<PaymentLog> payments;
  final DateTime selectedDayStart;
  final bool hasOverlap;
  final VoidCallback onTap;
  final ValueChanged<PaymentLog> onAcceptPayment;
  final ValueChanged<int> onAdjustEndMinutes;
  final ValueChanged<PaymentLog>? onEditPayment;
  final ValueChanged<PaymentLog>? onDeletePayment;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final s = block.startUtc.toLocal();
    final e = block.endUtc.toLocal();
    final crosses = block.crossesLocalMidnight;
    final startDay = DateTime(s.year, s.month, s.day);
    final timeStr = crosses && startDay.isBefore(selectedDayStart)
        ? '전일 ${_hhmm(s)}~${_hhmm(e)}'
        : crosses
        ? '${_hhmm(s)}~익일 ${_hhmm(e)}'
        : '${_hhmm(s)}~${_hhmm(e)}';

    return DragTarget<PaymentLog>(
      onAcceptWithDetails: (d) => onAcceptPayment(d.data),
      builder: (context, candidates, _) {
        final targeted = candidates.isNotEmpty;
        return Padding(
          padding: const EdgeInsets.only(bottom: TdaySpace.s8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(TdayRadius.md),
            child: Container(
              padding: const EdgeInsets.all(TdaySpace.s12),
              decoration: BoxDecoration(
                color: targeted ? cs.primaryContainer : cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                border: Border.all(
                  color: targeted ? cs.primary : cs.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: cs.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          timeStr,
                          style: tt.labelSmall?.tabular.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: '-15분',
                        onPressed: () => onAdjustEndMinutes(-15),
                        icon: const Icon(Icons.remove_circle_outline, size: 15),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: '+15분',
                        onPressed: () => onAdjustEndMinutes(15),
                        icon: const Icon(Icons.add_circle_outline, size: 15),
                      ),
                    ],
                  ),
                  const SizedBox(height: TdaySpace.s4),
                  Row(
                    children: [
                      if (category != null) ...[
                        TdayCategoryBadgeAvatar(
                          tone: category!.tone,
                          iconName: category!.iconName,
                          categoryName: category!.name,
                          size: 24,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          block.title,
                          style: tt.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (block.photoPaths.isNotEmpty) ...[
                        const SizedBox(width: TdaySpace.s8),
                        TdayAttachmentThumbnail(
                          paths: block.photoPaths,
                          photoCloudIds: block.photoCloudIds,
                          size: 36,
                        ),
                      ],
                    ],
                  ),
                  if (crosses || hasOverlap) ...[
                    const SizedBox(height: TdaySpace.s4),
                    Wrap(
                      spacing: TdaySpace.s4,
                      runSpacing: TdaySpace.s4,
                      children: [
                        if (crosses)
                          _MiniPill(
                            label: startDay.isBefore(selectedDayStart)
                                ? '전일 연결'
                                : '익일 연결',
                            bg: cs.tertiaryContainer,
                            fg: cs.onTertiaryContainer,
                          ),
                        if (hasOverlap)
                          _MiniPill(
                            label: '시간 겹침',
                            bg: cs.errorContainer,
                            fg: cs.onErrorContainer,
                          ),
                      ],
                    ),
                  ],
                  if (payments.isNotEmpty) ...[
                    const SizedBox(height: TdaySpace.s8),
                    for (final p in payments) ...[
                      Text(
                        '${p.merchant} ${formatKrw(p.amount)}',
                        style: tt.labelSmall?.tabular.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (onEditPayment != null || onDeletePayment != null) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (onEditPayment != null)
                              _CrudPillChip(
                                icon: Icons.edit_outlined,
                                label: '수정',
                                bg: cs.primaryContainer,
                                fg: cs.onPrimaryContainer,
                                onTap: () => onEditPayment!(p),
                              ),
                            if (onDeletePayment != null)
                              _CrudPillChip(
                                icon: Icons.delete_outline,
                                label: '지출 삭제',
                                bg: context.tdayColors.destructiveBg,
                                fg: context.tdayColors.destructiveFg,
                                onTap: () => onDeletePayment!(p),
                              ),
                          ],
                        ),
                      ],
                    ],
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

class _MiniPill extends StatelessWidget {
  const _MiniPill({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TdayRadius.xs),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }
}

/// Mobile/Tablet (`< 1024`) ReactBits `timeline-3` horizontal time-slot ruler card.
class MobileTimeline3Card extends StatefulWidget {
  const MobileTimeline3Card({
    super.key,
    required this.blocks,
    required this.payments,
    required this.nowLocal,
    this.onEditPayment,
    this.onDeletePayment,
  });

  final List<ActivityBlock> blocks;
  final List<PaymentLog> payments;
  final DateTime nowLocal;
  final ValueChanged<PaymentLog>? onEditPayment;
  final ValueChanged<PaymentLog>? onDeletePayment;

  @override
  State<MobileTimeline3Card> createState() => _MobileTimeline3CardState();
}

class _MobileTimeline3CardState extends State<MobileTimeline3Card> {
  static const _slots = [
    (chip: '07시', display: '07:00', theme: '아침 루틴 & 하루 시작', min: 0, max: 10),
    (chip: '10시', display: '10:00', theme: '오전 집중 블록', min: 10, max: 12),
    (chip: '12시', display: '12:00', theme: '점심 & 재충전', min: 12, max: 15),
    (chip: '15시', display: '15:00', theme: '오후 실행 & 협업', min: 15, max: 18),
    (chip: '18시', display: '18:00', theme: '저녁 식사 & 개인 시간', min: 18, max: 21),
    (chip: '21시', display: '21:00', theme: '야간 마감 & 회고', min: 21, max: 24),
  ];

  late int _selectedIdx = _initialIndex();
  final List<GlobalKey> _slotKeys = List.generate(
    _slots.length,
    (_) => GlobalKey(),
  );

  int _initialIndex() {
    final h = widget.nowLocal.hour;
    final idx = _slots.indexWhere((s) => h >= s.min && h < s.max);
    return idx >= 0 ? idx : 0;
  }

  void _selectSlot(int idx) {
    if (idx == _selectedIdx || idx < 0 || idx >= _slots.length) return;
    setState(() => _selectedIdx = idx);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _slotKeys[idx].currentContext;
      if (ctx != null) {
        final disableAnim = MediaQuery.disableAnimationsOf(context);
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: disableAnim
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final slot = _slots[_selectedIdx];
    final slotBlocks = widget.blocks.where((b) {
      final h = b.startUtc.toLocal().hour;
      return h >= slot.min && h < slot.max;
    }).toList();
    final slotMins = slotBlocks.fold<int>(
      0,
      (sum, b) => sum + b.durationMinutes,
    );
    final slotPayments = widget.payments
        .where(
          (p) =>
              !p.isCancelled &&
              slotBlocks.any((b) => b.id == p.activityBlockId),
        )
        .toList();
    final slotSpend = slotPayments.fold<int>(
      0,
      (sum, p) => sum + p.effectiveAmount,
    );

    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
        side: BorderSide(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '오늘의 하루, 시간의 흐름대로.',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              '시간대를 선택해 완료한 일과와 소비를 확인하세요.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: TdaySpace.s8),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                final minSlotW = (44.0 * textScale).clamp(44.0, 80.0);
                final needsScroll =
                    constraints.maxWidth < minSlotW * _slots.length;
                final slotW = needsScroll
                    ? minSlotW
                    : constraints.maxWidth / _slots.length;
                final totalW = slotW * _slots.length;
                final barRow = SizedBox(
                  width: totalW,
                  height: 48,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(height: 1.5, color: cs.outlineVariant),
                      ),
                      AnimatedPositioned(
                        duration: disableAnim
                            ? Duration.zero
                            : const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        left: _selectedIdx * slotW,
                        bottom: 0,
                        width: slotW,
                        height: 3,
                        child: Container(color: cs.primary),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < _slots.length; i++)
                            SizedBox(
                              key: _slotKeys[i],
                              width: slotW,
                              height: 48,
                              child: InkWell(
                                onTap: () => _selectSlot(i),
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _slots[i].chip,
                                        maxLines: 1,
                                        softWrap: false,
                                        style: tt.labelMedium?.tabular.copyWith(
                                          color: i == _selectedIdx
                                              ? cs.primary
                                              : cs.onSurfaceVariant,
                                          fontWeight: i == _selectedIdx
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
                if (!needsScroll) return barRow;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: barRow,
                );
              },
            ),
            const SizedBox(height: TdaySpace.s12),
            TdaySwipeTabView(
              selectedIndex: _selectedIdx,
              tabCount: _slots.length,
              onSelectIndex: _selectSlot,
              child: Column(
                key: ValueKey('timeline3_slot_${slot.chip}'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(TdayRadius.lg),
                    child: SizedBox(
                      height: 88,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(
                              end: _selectedIdx / (_slots.length - 1),
                            ),
                            duration: disableAnim
                                ? Duration.zero
                                : const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            builder: (context, progress, _) => CustomPaint(
                              painter: _HorizonBannerPainter(
                                progress: progress,
                                startColor: cs.primaryContainer,
                                endColor: cs.tertiaryContainer,
                                sunColor: cs.primary,
                                mountainFar: cs.primary.withValues(alpha: 0.16),
                                mountainNear: cs.primary.withValues(
                                  alpha: 0.28,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: TdaySpace.s8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: cs.onSurface.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(
                                  TdayRadius.full,
                                ),
                              ),
                              child: Text(
                                '활동 ${formatDurationMinutes(slotMins)} · 지출 ${formatKrw(slotSpend)}',
                                style: tt.labelSmall?.tabular.copyWith(
                                  color: cs.surface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(TdaySpace.s12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  slot.display,
                                  style: TdayTypography.numberLarge.copyWith(
                                    fontSize: 32,
                                    color: cs.onPrimaryContainer,
                                  ),
                                ),
                                const SizedBox(width: TdaySpace.s12),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.bottomLeft,
                                    child: Text(
                                      slot.theme,
                                      style: tt.titleSmall?.copyWith(
                                        color: cs.onPrimaryContainer,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: TdaySpace.s12),
                  Container(
                    padding: const EdgeInsets.all(TdaySpace.s12),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(TdayRadius.lg),
                    ),
                    child: Column(
                      children: [
                        _DlRow(
                          label: '시간 구간',
                          value: '${slot.min}:00–${slot.max}:00',
                        ),
                        const SizedBox(height: TdaySpace.s4),
                        _DlRow(label: '기록된 일과', value: '${slotBlocks.length}건'),
                        const SizedBox(height: TdaySpace.s4),
                        _DlRow(
                          label: '활동 · 지출',
                          value:
                              '${formatDurationMinutes(slotMins)} · ${formatKrw(slotSpend)}',
                        ),
                        if (slotPayments.isNotEmpty &&
                            (widget.onEditPayment != null ||
                                widget.onDeletePayment != null)) ...[
                          const SizedBox(height: TdaySpace.s8),
                          for (final p in slotPayments)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${p.merchant} ${formatKrw(p.amount)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.labelSmall?.tabular,
                                    ),
                                  ),
                                  if (widget.onEditPayment != null) ...[
                                    _CrudPillChip(
                                      icon: Icons.edit_outlined,
                                      label: '지출 수정',
                                      bg: cs.primaryContainer,
                                      fg: cs.onPrimaryContainer,
                                      onTap: () => widget.onEditPayment!(p),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  if (widget.onDeletePayment != null)
                                    _CrudPillChip(
                                      icon: Icons.delete_outline,
                                      label: '지출 삭제',
                                      bg: context.tdayColors.destructiveBg,
                                      fg: context.tdayColors.destructiveFg,
                                      onTap: () => widget.onDeletePayment!(p),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CrudPillChip extends StatelessWidget {
  const _CrudPillChip({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(TdayRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: fg, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _DlRow extends StatelessWidget {
  const _DlRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Text(
          label,
          style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(width: TdaySpace.s8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelLarge?.tabular.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _HorizonBannerPainter extends CustomPainter {
  const _HorizonBannerPainter({
    required this.progress,
    required this.startColor,
    required this.endColor,
    required this.sunColor,
    required this.mountainFar,
    required this.mountainNear,
  });

  final double progress;
  final Color startColor;
  final Color endColor;
  final Color sunColor;
  final Color mountainFar;
  final Color mountainNear;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [startColor, endColor],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    final sunX = size.width * (0.2 + 0.65 * progress);
    final sunY = size.height * (0.68 - 0.36 * (1 - (progress - 0.5).abs() * 2));
    canvas.drawCircle(
      Offset(sunX, sunY),
      20,
      Paint()..color = sunColor.withValues(alpha: 0.2),
    );

    final farPath = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.62)
      ..quadraticBezierTo(
        size.width * 0.28,
        size.height * 0.42,
        size.width * 0.55,
        size.height * 0.64,
      )
      ..quadraticBezierTo(
        size.width * 0.82,
        size.height * 0.48,
        size.width,
        size.height * 0.58,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(farPath, Paint()..color = mountainFar);

    final nearPath = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.78)
      ..quadraticBezierTo(
        size.width * 0.38,
        size.height * 0.58,
        size.width * 0.72,
        size.height * 0.76,
      )
      ..quadraticBezierTo(
        size.width * 0.88,
        size.height * 0.68,
        size.width,
        size.height * 0.74,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(nearPath, Paint()..color = mountainNear);
  }

  @override
  bool shouldRepaint(_HorizonBannerPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.startColor != startColor ||
      oldDelegate.endColor != endColor;
}
