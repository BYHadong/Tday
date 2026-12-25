import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'calendar_profile_palette.dart';
import 'calendar_widgets.dart';

/// Result returned by [TodoAuthoringModal].
typedef TodoAuthoringResult = ({
  String action,
  TodoSchedule item,
  TodoSchedule? movedFromRemote,
});

const String _kLocalProfileId = '__local__';

/// Unified card-based authoring modal for Todo, Schedule, and Habit (루틴).
class TodoAuthoringModal extends ConsumerStatefulWidget {
  const TodoAuthoringModal({
    super.key,
    required this.store,
    required this.initialDate,
    required this.initialTab,
    this.existing,
  });

  final TdayStore store;
  final DateTime initialDate;
  final CalendarDetailTab initialTab;
  final TodoSchedule? existing;

  @override
  ConsumerState<TodoAuthoringModal> createState() => _TodoAuthoringModalState();
}

class _TodoAuthoringModalState extends ConsumerState<TodoAuthoringModal> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _memoCtrl;
  late final TextEditingController _unitCtrl;
  late TimeOfDay _selectedTime;
  late TodoType _type;
  late DateTime _date;
  String? _categoryId;
  String _repeat = '매일';
  String? _selectedProfileId;

  static const _timePresets = ['09:00', '12:00', '18:00', '21:00'];
  static const _repeatOptions = ['매일', '평일', '주말'];
  static const _unitPresets = ['30분', '1시간', '2L', '10분'];

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleCtrl = TextEditingController(text: existing?.title ?? '');
    _memoCtrl = TextEditingController(
      text: existing?.notes ?? existing?.location ?? '',
    );
    _unitCtrl = TextEditingController(text: existing?.targetUnit ?? '');
    final localDue = existing?.dueAtUtc?.toLocal();
    _date = localDue != null
        ? DateTime(localDue.year, localDue.month, localDue.day)
        : DateTime(
            widget.initialDate.year,
            widget.initialDate.month,
            widget.initialDate.day,
          );
    _selectedTime = localDue != null
        ? TimeOfDay(hour: localDue.hour, minute: localDue.minute)
        : const TimeOfDay(hour: 10, minute: 0);
    _type =
        existing?.type ??
        switch (widget.initialTab) {
          CalendarDetailTab.todo => TodoType.todo,
          CalendarDetailTab.schedule => TodoType.schedule,
          CalendarDetailTab.habit => TodoType.habit,
        };
    _categoryId = existing?.categoryId;
    if (existing != null && existing.repeatRule.trim().isNotEmpty) {
      _repeat = existing.repeatRule.trim();
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _memoCtrl.dispose();
    _unitCtrl.dispose();
    super.dispose();
  }

  List<GoogleCalendarInfo> _mergedCalendars(GoogleSyncState syncState) {
    final byId = <String, GoogleCalendarInfo>{};
    for (final cal in syncState.calendars) {
      byId[cal.id] = cal;
    }
    for (final known in widget.store.knownGoogleCalendars) {
      final live = byId[known.id];
      byId[known.id] = live == null
          ? known
          : GoogleCalendarInfo(
              id: known.id,
              summary: known.summary,
              primary: live.primary || known.primary,
              backgroundColor: live.backgroundColor ?? known.backgroundColor,
              accessRole: live.accessRole ?? known.accessRole,
            );
    }
    return byId.values.toList();
  }

  String _resolvePrimaryId(List<GoogleCalendarInfo> calendars) {
    for (final cal in calendars) {
      if (cal.primary) return cal.id;
    }
    return 'primary';
  }

  String _normalizeCalendarId(String? rawId, String primaryId) {
    if (rawId == null || rawId.isEmpty) return _kLocalProfileId;
    if (rawId == 'primary') return primaryId;
    return rawId;
  }

  List<GoogleCalendarInfo> _selectableProfiles(
    List<GoogleCalendarInfo> allCalendars,
  ) {
    final writable = allCalendars.where((c) => c.isWritable).toList();
    final existingCalId = widget.existing?.externalCalendarId;
    if (existingCalId != null && writable.every((c) => c.id != existingCalId)) {
      final existingCal = allCalendars.cast<GoogleCalendarInfo?>().firstWhere(
        (c) => c?.id == existingCalId,
        orElse: () => GoogleCalendarInfo(
          id: existingCalId,
          summary: existingCalId == 'primary' ? '기본 캘린더' : existingCalId,
          primary: existingCalId == 'primary',
        ),
      );
      if (existingCal != null) {
        writable.add(existingCal);
      }
    }
    writable.sort((a, b) {
      if (a.primary != b.primary) return a.primary ? -1 : 1;
      final aVis = widget.store.isCalendarProfileVisible(a.id);
      final bVis = widget.store.isCalendarProfileVisible(b.id);
      if (aVis != bVis) return aVis ? -1 : 1;
      return a.summary.toLowerCase().compareTo(b.summary.toLowerCase());
    });
    return writable;
  }

  String _defaultProfileId(
    List<GoogleCalendarInfo> writableProfiles,
    String primaryId,
  ) {
    final existing = widget.existing;
    if (existing != null && existing.type == TodoType.schedule) {
      if (existing.externalCalendarId != null) {
        final norm = _normalizeCalendarId(
          existing.externalCalendarId,
          primaryId,
        );
        if (writableProfiles.any((c) => c.id == norm)) return norm;
        if (writableProfiles.any((c) => c.id == existing.externalCalendarId)) {
          return existing.externalCalendarId!;
        }
      }
      if (existing.externalSource == 'googleCalendar' &&
          writableProfiles.isNotEmpty) {
        return primaryId;
      }
      return _kLocalProfileId;
    }

    if (writableProfiles.isEmpty) return _kLocalProfileId;
    for (final cal in writableProfiles) {
      if (cal.primary && widget.store.isCalendarProfileVisible(cal.id)) {
        return cal.id;
      }
    }
    for (final cal in writableProfiles) {
      if (widget.store.isCalendarProfileVisible(cal.id)) {
        return cal.id;
      }
    }
    return writableProfiles.first.id;
  }

  void _submit(List<GoogleCalendarInfo> allCalendars) {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;
    final due = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _selectedTime.hour,
      _selectedTime.minute,
    ).toUtc();
    final existing = widget.existing;
    final memoText = _memoCtrl.text.trim();
    final nextEndAtUtc =
        existing?.dueAtUtc != null && existing?.endAtUtc != null
        ? due.add(existing!.endAtUtc!.difference(existing.dueAtUtc!))
        : existing?.endAtUtc;

    if (_type == TodoType.schedule) {
      final primaryId = _resolvePrimaryId(allCalendars);
      final writable = _selectableProfiles(allCalendars);
      final selectedId =
          _selectedProfileId ?? _defaultProfileId(writable, primaryId);
      final targetCalId = selectedId == _kLocalProfileId ? null : selectedId;

      if (targetCalId != null &&
          widget.store.hasExplicitGoogleCalendarSelection &&
          !widget.store.isCalendarProfileVisible(targetCalId)) {
        widget.store.setSelectedGoogleCalendarIds({
          ...widget.store.selectedGoogleCalendarIds,
          targetCalId,
        }, purgeUnselected: false);
      }

      final oldNorm = existing == null
          ? null
          : _normalizeCalendarId(existing.externalCalendarId, primaryId);
      final newNorm = _normalizeCalendarId(targetCalId, primaryId);
      final movedRemoteProfile =
          existing != null &&
          existing.externalId != null &&
          oldNorm != null &&
          oldNorm != newNorm;

      final base = existing != null
          ? existing.copyWith(
              title: title,
              type: _type,
              dueAtUtc: due,
              endAtUtc: nextEndAtUtc,
              categoryId: _categoryId,
              notes: memoText.isEmpty ? null : memoText,
              clearNotes: memoText.isEmpty,
              targetUnit: _unitCtrl.text.trim().isEmpty
                  ? null
                  : _unitCtrl.text.trim(),
              externalCalendarId: targetCalId,
              clearExternalCalendarId: targetCalId == null,
              clearExternalSyncFields: movedRemoteProfile,
              externalSource: movedRemoteProfile
                  ? (targetCalId == null ? null : 'googleCalendar')
                  : existing.externalSource,
            )
          : TodoSchedule(
              id: 'todo_${DateTime.now().microsecondsSinceEpoch}',
              title: title,
              type: _type,
              dueAtUtc: due,
              categoryId: _categoryId,
              notes: memoText.isEmpty ? null : memoText,
              externalCalendarId: targetCalId,
              externalSource: targetCalId == null ? null : 'googleCalendar',
            );

      widget.store.upsertTodo(base);
      Navigator.of(context).pop<TodoAuthoringResult>((
        action: 'upsert',
        item: base,
        movedFromRemote: movedRemoteProfile ? existing : null,
      ));
      return;
    }

    final item = existing != null
        ? existing.copyWith(
            title: title,
            type: _type,
            dueAtUtc: due,
            endAtUtc: nextEndAtUtc,
            categoryId: _categoryId,
            repeatRule: _type == TodoType.habit ? _repeat : existing.repeatRule,
            targetUnit: _unitCtrl.text.trim().isEmpty
                ? null
                : _unitCtrl.text.trim(),
          )
        : TodoSchedule(
            id: 'todo_${DateTime.now().microsecondsSinceEpoch}',
            title: title,
            type: _type,
            dueAtUtc: due,
            categoryId: _categoryId,
            repeatRule: _type == TodoType.habit ? _repeat : '',
            targetUnit: _unitCtrl.text.trim().isEmpty
                ? null
                : _unitCtrl.text.trim(),
          );
    widget.store.upsertTodo(item);
    Navigator.of(context).pop<TodoAuthoringResult>((
      action: 'upsert',
      item: item,
      movedFromRemote: null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final syncState = ref.watch(googleSyncControllerProvider);
    final allCalendars = _mergedCalendars(syncState);
    final primaryId = _resolvePrimaryId(allCalendars);
    final writableProfiles = _selectableProfiles(allCalendars);
    final effectiveProfileId =
        _selectedProfileId ?? _defaultProfileId(writableProfiles, primaryId);
    final hasReadOnlyCalendars = allCalendars.any((c) => !c.isWritable);
    final profileColors = CalendarProfilePalette.resolveAll(
      calendars: allCalendars,
      brightness: Theme.of(context).brightness,
    );
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return TdayAuthoringShell(
      heroIcon: switch (_type) {
        TodoType.todo => Icons.task_alt,
        TodoType.schedule => Icons.event_rounded,
        TodoType.habit => Icons.loop_rounded,
      },
      title: existing == null ? '할 일 · 예정 · 루틴 카드 작성' : '할 일 · 예정 · 루틴 수정 · 삭제',
      subtitle: '유형·일시·반복 주기와 캘린더 프로필을 카드로 설정합니다',
      leadingFooterAction: existing == null
          ? null
          : TdayAuthoringDestructiveButton(
              label: '삭제',
              tooltip: '일정 삭제',
              onPressed: () {
                widget.store.deleteTodo(existing.id);
                Navigator.of(context).pop<TodoAuthoringResult>((
                  action: 'delete',
                  item: existing,
                  movedFromRemote: null,
                ));
              },
            ),
      onSubmit: () => _submit(allCalendars),
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '유형',
          child: TdayAuthoringIconTileRow<TodoType>(
            options: const [
              TdayAuthoringIconTileOption(
                value: TodoType.todo,
                label: '할일',
                icon: Icons.task_alt,
              ),
              TdayAuthoringIconTileOption(
                value: TodoType.schedule,
                label: '예정',
                icon: Icons.event_rounded,
              ),
              TdayAuthoringIconTileOption(
                value: TodoType.habit,
                label: '루틴',
                icon: Icons.loop_rounded,
              ),
            ],
            selected: _type,
            onSelected: (v) => setState(() => _type = v),
          ),
        ),
        if (_type == TodoType.schedule)
          TdayAuthoringSectionCard(
            icon: Icons.account_circle_outlined,
            title: '저장할 캘린더 프로필',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < writableProfiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s4),
                  _ProfileOptionTile(
                    key: ValueKey(
                      'todo_authoring_profile_${writableProfiles[i].id}',
                    ),
                    label: writableProfiles[i].summary,
                    subtitle: !writableProfiles[i].isWritable
                        ? '읽기 전용 캘린더'
                        : (writableProfiles[i].primary
                              ? '기본 Google 캘린더'
                              : 'Google 캘린더'),
                    accentColor:
                        profileColors[writableProfiles[i].id]?.accent ??
                        cs.primary,
                    selected: effectiveProfileId == writableProfiles[i].id,
                    onTap: () => setState(
                      () => _selectedProfileId = writableProfiles[i].id,
                    ),
                  ),
                ],
                if (writableProfiles.isNotEmpty)
                  const SizedBox(height: TdaySpace.s4),
                _ProfileOptionTile(
                  key: const ValueKey('todo_authoring_profile_local'),
                  label: 'Tday 로컬 일정',
                  subtitle: 'Google 캘린더로 올리지 않고 이 기기·연동 기기에만 저장',
                  accentColor: cs.outline,
                  selected: effectiveProfileId == _kLocalProfileId,
                  onTap: () =>
                      setState(() => _selectedProfileId = _kLocalProfileId),
                ),
                if (hasReadOnlyCalendars) ...[
                  const SizedBox(height: TdaySpace.s8),
                  Text(
                    '구독 · 읽기 전용 캘린더는 일정을 저장할 수 없어 목록에서 제외됩니다.',
                    style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        TdayAuthoringSectionCard(
          icon: Icons.edit_outlined,
          title: '내용',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                maxLength: 80,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '예: 물프 발표 슬라이드 점검',
                ).copyWith(labelText: '제목'),
              ),
              if (_type == TodoType.schedule) ...[
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: _memoCtrl,
                  maxLength: 1000,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  buildCounter: (
                    _, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => null,
                  decoration: TdayAuthoringInputDecoration.of(
                    context,
                    hintText: '장소 또는 메모를 입력하세요',
                  ).copyWith(labelText: '장소 또는 메모 (선택)'),
                ),
              ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.schedule_outlined,
          title: '날짜 및 시간',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final dateField = TdayDatePickerField(
                    label: '날짜',
                    date: _date,
                    onChanged: (d) => setState(() => _date = d),
                  );
                  final timeField = TdayTimePickerField(
                    label: '시간',
                    time: _selectedTime,
                    title: '시간 선택',
                    onChanged: (t) => setState(() => _selectedTime = t),
                  );
                  if (constraints.maxWidth < 320) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        dateField,
                        const SizedBox(height: TdaySpace.s8),
                        timeField,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: dateField),
                      const SizedBox(width: TdaySpace.s8),
                      Expanded(child: timeField),
                    ],
                  );
                },
              ),
              const SizedBox(height: TdaySpace.s8),
              TdayAuthoringQuickChips(
                labels: _timePresets,
                onTap: (preset) {
                  final parts = preset.split(':');
                  final h = int.tryParse(parts[0]) ?? 10;
                  final m = int.tryParse(parts[1]) ?? 0;
                  setState(() => _selectedTime = TimeOfDay(hour: h, minute: m));
                },
              ),
            ],
          ),
        ),
        if (_type == TodoType.habit)
          TdayAuthoringSectionCard(
            icon: Icons.loop_rounded,
            title: '루틴 설정',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: TdaySpace.s8,
                  runSpacing: TdaySpace.s8,
                  children: [
                    for (final r in _repeatOptions)
                      ChoiceChip(
                        label: Text(r),
                        selected: _repeat == r,
                        onSelected: (_) => setState(() => _repeat = r),
                      ),
                  ],
                ),
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: _unitCtrl,
                  maxLength: 24,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  buildCounter: (
                    _, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => null,
                  decoration: TdayAuthoringInputDecoration.of(context)
                      .copyWith(labelText: '목표 단위 (예: 2L, 30분)'),
                ),
                const SizedBox(height: TdaySpace.s8),
                TdayAuthoringQuickChips(
                  labels: _unitPresets,
                  onTap: (u) => setState(() => _unitCtrl.text = u),
                ),
              ],
            ),
          ),
        TdayAuthoringSectionCard(
          icon: Icons.folder_outlined,
          title: '카테고리',
          child: TdayAuthoringCategoryPicker(
            categories: widget.store.categories,
            selectedId: _categoryId,
            onSelected: (cat) => setState(
              () => _categoryId = _categoryId == cat.id ? null : cat.id,
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileOptionTile extends StatelessWidget {
  const _ProfileOptionTile({
    super.key,
    required this.label,
    required this.subtitle,
    required this.accentColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final Color accentColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: selected
          ? cs.primaryContainer.withValues(alpha: 0.35)
          : cs.surface,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s12,
            vertical: TdaySpace.s8,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(TdayRadius.md),
            border: Border.all(
              color: selected ? cs.primary : cs.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: TdaySpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected ? cs.primary : cs.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
