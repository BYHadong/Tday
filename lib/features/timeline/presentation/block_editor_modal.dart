import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'routine_authoring_form.dart';

/// `MODAL-03` Soft Glass + Aurora ActivityBlock create/edit/delete modal.
class BlockEditorModal extends StatefulWidget {
  const BlockEditorModal({
    super.key,
    required this.store,
    required this.clock,
    required this.selectedDayStart,
    required this.existing,
    this.onSaved,
  });

  final TdayStore store;
  final Clock clock;
  final DateTime selectedDayStart;
  final ActivityBlock? existing;
  final VoidCallback? onSaved;

  @override
  State<BlockEditorModal> createState() => _BlockEditorModalState();
}

class _BlockEditorModalState extends State<BlockEditorModal> {
  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late String _categoryId;
  late List<String> _photoPaths;
  bool _endsNextDay = false;
  bool _isRoutineTab = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleController = TextEditingController(text: existing?.title ?? '');
    _noteController = TextEditingController(text: existing?.note ?? '');
    _photoPaths = List<String>.from(existing?.photoPaths ?? const []);

    final DateTime startLocal;
    final DateTime endLocal;
    if (existing != null && existing.id.isNotEmpty) {
      startLocal = existing.startUtc.toLocal();
      endLocal = existing.endUtc.toLocal();
      _endsNextDay = existing.crossesLocalMidnight;
    } else {
      final dayBase = DateTime(
        widget.selectedDayStart.year,
        widget.selectedDayStart.month,
        widget.selectedDayStart.day,
      );
      final dayEnd = dayBase.add(const Duration(days: 1));
      final dayBlocks = widget.store.activities.where((a) {
        final s = a.startUtc.toLocal();
        final e = a.endUtc.toLocal();
        return !a.isDeleted && e.isAfter(dayBase) && s.isBefore(dayEnd);
      }).toList();
      final slot = resolveNextTimelineSlot(
        dayBlocks: dayBlocks,
        selectedDayStart: dayBase,
        nowLocal: widget.clock().toLocal(),
      );
      startLocal = slot.startLocal;
      endLocal = slot.endLocal;
      _endsNextDay = slot.crossesMidnight;
    }
    _startTime = TimeOfDay(hour: startLocal.hour, minute: startLocal.minute);
    _endTime = TimeOfDay(hour: endLocal.hour, minute: endLocal.minute);

    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense)
        .toList();
    _categoryId =
        existing?.categoryId ??
        (timeCats.isNotEmpty
            ? timeCats.first.id
            : widget.store.categories.first.id);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  DateTime _toDateTime(
    TimeOfDay time,
    DateTime dayBase, {
    bool nextDay = false,
  }) {
    final base = nextDay ? dayBase.add(const Duration(days: 1)) : dayBase;
    return DateTime(base.year, base.month, base.day, time.hour, time.minute);
  }

  int _computedDurationMinutes() {
    final start = _toDateTime(_startTime, widget.selectedDayStart);
    var end = _toDateTime(
      _endTime,
      widget.selectedDayStart,
      nextDay: _endsNextDay,
    );
    if (!end.isAfter(start)) {
      end = start.add(const Duration(hours: 1));
    }
    return end.difference(start).inMinutes;
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;
    final now = widget.clock().toUtc();
    final existing = widget.existing;
    final isNew = existing == null || existing.id.isEmpty;
    final start = _toDateTime(_startTime, widget.selectedDayStart).toUtc();
    var end = _toDateTime(
      _endTime,
      widget.selectedDayStart,
      nextDay: _endsNextDay,
    ).toUtc();
    if (!end.isAfter(start)) {
      end = start.add(const Duration(hours: 1));
    }
    final overlaps = widget.store
        .findOverlappingActivities(start, end)
        .where((a) => a.id != existing?.id)
        .toList();
    if (overlaps.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('시간 중복 경고'),
          content: Text('기존 일과(${overlaps.first.title})와 시간이 겹칩니다. 그래도 저장할까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('저장'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }

    final retainedCloudIds = <String, String>{};
    final priorCloudIds = existing?.photoCloudIds ?? const {};
    if (priorCloudIds.isNotEmpty && _photoPaths.isNotEmpty) {
      final retainedKeys = <String>{
        for (final p in _photoPaths) ...[p, p.split(RegExp(r'[/\\]')).last],
      };
      for (final entry in priorCloudIds.entries) {
        if (retainedKeys.contains(entry.key)) {
          retainedCloudIds[entry.key] = entry.value;
        }
      }
    }

    widget.store.upsertActivity(
      ActivityBlock(
        id: isNew ? 'act_${now.millisecondsSinceEpoch}' : existing.id,
        title: title,
        startUtc: start,
        endUtc: end,
        categoryId: _categoryId,
        note: _noteController.text.trim(),
        photoPaths: _photoPaths,
        photoCloudIds: retainedCloudIds,
        sourceVersion: isNew ? SourceVersion.manual : SourceVersion.userEdited,
        updatedAtUtc: now,
      ),
    );
    widget.onSaved?.call();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existing;
    if (existing == null || existing.id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('일과 삭제'),
        content: const Text('이 일과를 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    widget.store.deleteActivity(existing.id);
    final latest = widget.store.changeLogs.isNotEmpty
        ? widget.store.changeLogs.first
        : null;
    Navigator.of(context).pop();
    if (latest != null) {
      showTdayMessengerSnackBar(
        messenger,
        message: '${existing.title} 일과를 삭제했습니다.',
        action: SnackBarAction(
          label: '되돌리기',
          onPressed: () => widget.store.revertChangeLog(latest.id),
        ),
      );
    }
  }

  void _openHistory() {
    final existing = widget.existing;
    if (existing == null) return;
    final logs = widget.store.changeLogs
        .where((c) => c.entityId == existing.id)
        .toList();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) => ChangeLogSheet(
        logs: logs,
        onRevert: (logId) {
          widget.store.revertChangeLog(logId);
        },
      ),
    );
  }

  void _applyDurationChip(String label) {
    final minutes = switch (label) {
      '+30분' => 30,
      '1시간' => 60,
      '1시간 30분' => 90,
      '2시간' => 120,
      _ => 60,
    };
    final startLocal = _toDateTime(_startTime, widget.selectedDayStart);
    final endLocal = startLocal.add(Duration(minutes: minutes));
    final crossesMidnight =
        endLocal.day != startLocal.day ||
        endLocal.month != startLocal.month ||
        endLocal.year != startLocal.year;
    setState(() {
      _endTime = TimeOfDay(hour: endLocal.hour, minute: endLocal.minute);
      _endsNextDay = crossesMidnight;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final timeCats = widget.store.categories
        .where((c) => c.type != CategoryType.expense || c.id == _categoryId)
        .toList();
    final existing = widget.existing;
    final isEditing = existing != null && existing.id.isNotEmpty;
    if (!isEditing && _isRoutineTab) {
      return RoutineAuthoringForm(
        store: widget.store,
        selectedDayStart: widget.selectedDayStart,
        topHeader: TdayPillTabBar<bool>(
          items: const [
            TdayPillTabItem(value: false, label: '일상'),
            TdayPillTabItem(value: true, label: '루틴'),
          ],
          selected: true,
          onChanged: (v) => setState(() => _isRoutineTab = v),
        ),
      );
    }
    final linkedPayments = isEditing
        ? widget.store.payments
              .where((p) => p.activityBlockId == existing.id)
              .toList()
        : const <PaymentLog>[];
    final durationMinutes = _computedDurationMinutes();

    return TdayAuthoringShell(
      heroIcon: Icons.schedule_rounded,
      title: isEditing ? '일과 블록 수정 · 삭제' : '새 일과 추가',
      subtitle: '시간 구간, 활동 카테고리 및 연결된 지출을 편집하거나 삭제합니다',
      leadingFooterAction: isEditing
          ? TdayAuthoringDestructiveButton(
              label: '블록 삭제',
              tooltip: '일과 삭제',
              onPressed: _confirmDelete,
            )
          : null,
      submitLabel: isEditing ? '변경 저장' : '저장',
      onSubmit: _save,
      children: [
        if (!isEditing)
          TdayPillTabBar<bool>(
            items: const [
              TdayPillTabItem(value: false, label: '일상'),
              TdayPillTabItem(value: true, label: '루틴'),
            ],
            selected: false,
            onChanged: (v) => setState(() => _isRoutineTab = v),
          ),
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '시간 구간 & 활동 제목',
          badgeText: '✨ 타임라인 편집',
          trailing: isEditing
              ? TextButton(onPressed: _openHistory, child: const Text('변경 이력'))
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TdayTimePickerField(
                      label: '시작 시각',
                      time: _startTime,
                      title: '시작 시각',
                      onChanged: (t) => setState(() => _startTime = t),
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: TdayTimePickerField(
                      label: '종료 시각',
                      time: _endTime,
                      title: '종료 시각',
                      onChanged: (t) => setState(() => _endTime = t),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: TdaySpace.s8,
                ),
                decoration: BoxDecoration(
                  color: tday.mint.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: tday.success.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '총 소요 시간',
                      style: tt.labelSmall?.copyWith(
                        color: tday.authoringCardMutedFg,
                      ),
                    ),
                    Text(
                      formatDurationMinutes(durationMinutes),
                      style: tt.labelLarge?.tabular.copyWith(
                        color: tday.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: const ['+30분', '1시간', '1시간 30분', '2시간'],
                onTap: _applyDurationChip,
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: _titleController,
                maxLength: 80,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                decoration:
                    TdayAuthoringInputDecoration.of(
                      context,
                      hintText: '예: 오전 집중 업무',
                    ).copyWith(
                      labelText: '일과 제목',
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: cs.primary, width: 1.25),
                      ),
                    ),
              ),
              const SizedBox(height: TdaySpace.s8),
              Material(
                color: tday.authoringFieldBg,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                  ),
                  title: const Text('익일 종료 (자정 연결)'),
                  value: _endsNextDay,
                  onChanged: (v) => setState(() => _endsNextDay = v),
                ),
              ),
            ],
          ),
        ),
        if (isEditing && linkedPayments.isNotEmpty)
          TdayAuthoringSectionCard(
            icon: Icons.receipt_long_outlined,
            title: '연결된 지출 내역 (${linkedPayments.length}건)',
            badgeText: '자동 시간 매칭됨',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < linkedPayments.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s8),
                  _LinkedPaymentCard(
                    payment: linkedPayments[i],
                    onUnlink: () {
                      widget.store.upsertPayment(
                        linkedPayments[i].copyWith(clearActivityBlockId: true),
                      );
                      setState(() {});
                    },
                  ),
                ],
              ],
            ),
          ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdayAuthoringCategoryPicker(
                categories: timeCats,
                selectedId: _categoryId,
                onSelected: (cat) => setState(() => _categoryId = cat.id),
              ),
              const SizedBox(height: TdaySpace.s12),
              TextField(
                controller: _noteController,
                minLines: 2,
                maxLines: null,
                maxLength: 1000,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                keyboardType: TextInputType.multiline,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '일과 메모를 입력하세요',
                ).copyWith(labelText: '메모'),
              ),
              const SizedBox(height: TdaySpace.s12),
              TdayPhotoAttachmentField(
                photoPaths: _photoPaths,
                photoCloudIds: widget.existing?.photoCloudIds ?? const {},
                onChanged: (next) => setState(() => _photoPaths = next),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LinkedPaymentCard extends StatelessWidget {
  const _LinkedPaymentCard({required this.payment, required this.onUnlink});

  final PaymentLog payment;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: tday.mint.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: cs.secondary.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: tday.heroGradientMid),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: TdaySpace.s8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            payment.merchant,
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatKrw(payment.amount),
                            style: tt.labelMedium?.tabular.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(76, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: TdaySpace.s12,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: onUnlink,
                      child: const Text('연결 해제'),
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
