import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../integrations/data/integration_settings.dart';
import 'calendar_widgets.dart';
import 'google_sync_bar.dart';

/// SCR-006: 캘린더 & 리마인드 (Mobile + PC).
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key, this.reservations, this.clock});
  final List<Reservation>? reservations;
  final Clock? clock;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  late DateTime _focusedMonth;
  late DateTime _selectedDate;
  bool _isWeekly = false;
  CalendarDetailTab _selectedTab = CalendarDetailTab.todo;
  late List<Reservation> _reservations;

  @override
  void initState() {
    super.initState();
    final now = (widget.clock ?? defaultClock)().toLocal();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDate = DateTime(now.year, now.month, now.day);
    _reservations = List.of(widget.reservations ?? const []);
    Future.microtask(() async {
      final settings = await ref
          .read(integrationSettingsProvider.notifier)
          .ensureLoaded();
      if (!mounted) return;
      if (settings.googleCalendarEnabled || settings.googleTasksEnabled) {
        await ref
            .read(googleSyncControllerProvider.notifier)
            .syncAll(
              calendarEnabled: settings.googleCalendarEnabled,
              tasksEnabled: settings.googleTasksEnabled,
            );
      }
    });
  }

  void _changeMonth(int delta) {
    setState(() {
      _focusedMonth = DateTime(
        _focusedMonth.year,
        _focusedMonth.month + delta,
        1,
      );
    });
  }

  void _approveReservation(Reservation r) {
    if (widget.reservations == null) {
      _store.approveReservation(r.id);
      return;
    }
    setState(() {
      final idx = _reservations.indexWhere((e) => e.id == r.id);
      if (idx != -1) {
        _reservations[idx] = r.copyWith(
          sourceVersion: SourceVersion.userEdited,
        );
      }
    });
  }

  void _convertToActivity(TodoSchedule item) {
    final block = _store.convertTodoToActivity(item.id);
    if (block == null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('${item.title} 일과로 전환했습니다.')));
    context.go(TdayRoute.timeline);
  }

  Future<void> _openTodoDialog([TodoSchedule? existing]) async {
    final result = await showDialog<({String action, TodoSchedule item})>(
      context: context,
      builder: (ctx) => _TodoEditDialog(
        store: _store,
        initialDate: _selectedDate,
        initialTab: _selectedTab,
        existing: existing,
      ),
    );
    if (result == null || !mounted) return;
    final settings = ref.read(integrationSettingsProvider);
    final enabled = switch (result.item.type) {
      TodoType.schedule => settings.googleCalendarEnabled,
      TodoType.todo => settings.googleTasksEnabled,
      TodoType.habit => false,
    };
    if (!enabled) return;
    final sync = ref.read(googleSyncControllerProvider.notifier);
    if (result.action == 'delete') {
      await sync.pushDelete(result.item, enabled: true);
    } else {
      await sync.pushCreateOrUpdate(result.item, enabled: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        return TdayStateView(
          mode: ref.watch(uiStateModeProvider),
          emptyTitle: '캘린더 일정이 없습니다',
          emptySubtitle: '할일이나 습관을 추가해 일정을 관리해보세요.',
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 1024;
              return _buildBody(context, isDesktop: isDesktop);
            },
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, {required bool isDesktop}) {
    final routineDates = _store.habitLogs
        .where((l) => l.isCompleted)
        .map((l) => l.dateKey)
        .toSet();
    final expenseDates = _store.payments
        .where((p) => !p.isCancelled)
        .map((p) => formatDateKey(p.timestampUtc.toLocal()))
        .toSet();

    final calendarPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CalendarMonthGrid(
          focusedMonth: _focusedMonth,
          selectedDate: _selectedDate,
          isWeekly: _isWeekly,
          routineDateKeys: routineDates,
          expenseDateKeys: expenseDates,
          onToggleWeekly: (v) => setState(() => _isWeekly = v),
          onChangeMonth: _changeMonth,
          onSelectDate: (d) => setState(() => _selectedDate = d),
        ),
        const SizedBox(height: TdaySpace.s8),
        const CalendarLegendRow(),
        const SizedBox(height: TdaySpace.s12),
        const GoogleSyncBar(),
      ],
    );

    final reservations = widget.reservations != null
        ? _reservations
        : _store.reservations;
    final detailPane = CalendarDetailPanel(
      store: _store,
      selectedTab: _selectedTab,
      selectedDate: _selectedDate,
      reservations: reservations,
      reminderEnabled: _store.reminderOverrides,
      onTabChanged: (t) => setState(() => _selectedTab = t),
      onToggleReminder: (id, enabled) => _store.setReminderEnabled(id, enabled),
      onApproveReservation: _approveReservation,
      onConvertToActivity: _convertToActivity,
      onAddItem: () => _openTodoDialog(),
      onEditItem: _openTodoDialog,
    );

    if (isDesktop) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          TdaySpace.s24,
          TdaySpace.s24,
          TdaySpace.s24,
          TdaySpace.listBottom,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 7,
              child: SingleChildScrollView(child: calendarPane),
            ),
            const SizedBox(width: TdaySpace.s24),
            Expanded(flex: 3, child: SingleChildScrollView(child: detailPane)),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.listBottom,
      ),
      children: [
        calendarPane,
        const SizedBox(height: TdaySpace.s16),
        detailPane,
      ],
    );
  }
}

class _TodoEditDialog extends StatefulWidget {
  const _TodoEditDialog({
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
  State<_TodoEditDialog> createState() => _TodoEditDialogState();
}

class _TodoEditDialogState extends State<_TodoEditDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _timeCtrl;
  late TodoType _type;
  late DateTime _date;
  String? _categoryId;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleCtrl = TextEditingController(text: existing?.title ?? '');
    _unitCtrl = TextEditingController(text: existing?.targetUnit ?? '');
    final localDue = existing?.dueAtUtc?.toLocal();
    _date = localDue != null
        ? DateTime(localDue.year, localDue.month, localDue.day)
        : DateTime(
            widget.initialDate.year,
            widget.initialDate.month,
            widget.initialDate.day,
          );
    final initialTime = localDue != null
        ? '${localDue.hour.toString().padLeft(2, '0')}:${localDue.minute.toString().padLeft(2, '0')}'
        : '10:00';
    _timeCtrl = TextEditingController(text: initialTime);
    _type =
        existing?.type ??
        switch (widget.initialTab) {
          CalendarDetailTab.todo => TodoType.todo,
          CalendarDetailTab.schedule => TodoType.schedule,
          CalendarDetailTab.habit => TodoType.habit,
        };
    _categoryId = existing?.categoryId;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _unitCtrl.dispose();
    _timeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  (int, int) _parseTime(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length == 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
        return (h, m);
      }
    }
    return (10, 0);
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final dateLabel =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

    return AlertDialog(
      title: Text(existing == null ? '새 항목 추가' : '항목 수정'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<TodoType>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: TodoType.todo, label: Text('할일')),
                ButtonSegment(value: TodoType.schedule, label: Text('예정')),
                ButtonSegment(value: TodoType.habit, label: Text('습관')),
              ],
              selected: {_type},
              onSelectionChanged: (v) => setState(() => _type = v.first),
            ),
            const SizedBox(height: TdaySpace.s8),
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: '제목'),
            ),
            const SizedBox(height: TdaySpace.s8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text(dateLabel),
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: TextField(
                    controller: _timeCtrl,
                    decoration: const InputDecoration(labelText: '시간 (HH:mm)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            DropdownButtonFormField<String?>(
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: '카테고리'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('없음')),
                ...widget.store.categories.map(
                  (c) => DropdownMenuItem<String?>(
                    value: c.id,
                    child: Text(c.name),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            if (_type == TodoType.habit) ...[
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: _unitCtrl,
                decoration: const InputDecoration(
                  labelText: '목표 단위 (예: 2L, 30분)',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (existing != null)
          TextButton(
            onPressed: () {
              widget.store.deleteTodo(existing.id);
              Navigator.of(context).pop((action: 'delete', item: existing));
            },
            child: Text(
              '삭제',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final title = _titleCtrl.text.trim();
            if (title.isEmpty) return;
            final (hour, minute) = _parseTime(_timeCtrl.text);
            final due = DateTime(
              _date.year,
              _date.month,
              _date.day,
              hour,
              minute,
            ).toUtc();
            final item = TodoSchedule(
              id:
                  existing?.id ??
                  'todo_${DateTime.now().microsecondsSinceEpoch}',
              title: title,
              type: _type,
              dueAtUtc: due,
              isCompleted: existing?.isCompleted ?? false,
              categoryId: _categoryId,
              targetUnit: _unitCtrl.text.trim().isEmpty
                  ? null
                  : _unitCtrl.text.trim(),
            );
            widget.store.upsertTodo(item);
            Navigator.of(context).pop((action: 'upsert', item: item));
          },
          child: const Text('저장'),
        ),
      ],
    );
  }
}
