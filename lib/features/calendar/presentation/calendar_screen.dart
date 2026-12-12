import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'calendar_widgets.dart';

/// SCR-006: 캘린더 & 리마인드 (Mobile + PC).
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    required this.store,
    this.reservations,
    this.clock,
    this.onOpenTimeline,
  });

  final TdayStore store;
  final List<Reservation>? reservations;
  final Clock? clock;
  final VoidCallback? onOpenTimeline;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _focusedMonth;
  late DateTime _selectedDate;
  bool _isWeekly = false;
  CalendarDetailTab _selectedTab = CalendarDetailTab.todo;
  final Map<String, bool> _reminderEnabled = {};
  late List<Reservation> _reservations;

  @override
  void initState() {
    super.initState();
    final now = (widget.clock ?? defaultClock)().toLocal();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDate = DateTime(now.year, now.month, now.day);
    _reservations = List.of(
      widget.reservations ??
          [
            Reservation(
              id: 'res_dental_1',
              title: '치과 정기검진',
              scheduledAtUtc: DateTime.utc(now.year, now.month, now.day, 6, 0),
              placeName: '강남역 치과',
              sourceVersion: SourceVersion.aiDraft,
            ),
          ],
    );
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
    setState(() {
      final idx = _reservations.indexWhere((e) => e.id == r.id);
      if (idx != -1) {
        _reservations[idx] = Reservation(
          id: r.id,
          title: r.title,
          scheduledAtUtc: r.scheduledAtUtc,
          placeName: r.placeName,
          sourceVersion: SourceVersion.userEdited,
        );
      }
    });
  }

  void _convertToActivity(TodoSchedule item) {
    final block = widget.store.convertTodoToActivity(item.id);
    if (block == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${item.title} 일과로 전환했습니다.')),
    );
    widget.onOpenTimeline?.call();
  }

  Future<void> _openTodoDialog([TodoSchedule? existing]) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final unitCtrl = TextEditingController(text: existing?.targetUnit ?? '');
    var type = existing?.type ??
        switch (_selectedTab) {
          CalendarDetailTab.todo => TodoType.todo,
          CalendarDetailTab.schedule => TodoType.schedule,
          CalendarDetailTab.habit => TodoType.habit,
        };
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(existing == null ? '새 항목 추가' : '항목 수정'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<TodoType>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: TodoType.todo, label: Text('할일')),
                  ButtonSegment(value: TodoType.schedule, label: Text('예정')),
                  ButtonSegment(value: TodoType.habit, label: Text('습관')),
                ],
                selected: {type},
                onSelectionChanged: (v) => setDlgState(() => type = v.first),
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: '제목'),
              ),
              if (type == TodoType.habit) ...[
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: unitCtrl,
                  decoration: const InputDecoration(labelText: '목표 단위 (예: 2L, 30분)'),
                ),
              ],
            ],
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () {
                  widget.store.deleteTodo(existing.id);
                  Navigator.of(ctx).pop();
                },
                child: Text(
                  '삭제',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) return;
                final due = DateTime(
                  _selectedDate.year,
                  _selectedDate.month,
                  _selectedDate.day,
                  10,
                  0,
                ).toUtc();
                widget.store.upsertTodo(
                  TodoSchedule(
                    id: existing?.id ??
                        'todo_${DateTime.now().microsecondsSinceEpoch}',
                    title: title,
                    type: type,
                    dueAtUtc: due,
                    isCompleted: existing?.isCompleted ?? false,
                    targetUnit: unitCtrl.text.trim().isEmpty
                        ? null
                        : unitCtrl.text.trim(),
                  ),
                );
                Navigator.of(ctx).pop();
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    unitCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        return TdayStateView(
          mode: widget.store.uiStateMode,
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
    final routineDates = widget.store.habitLogs
        .where((l) => l.isCompleted)
        .map((l) => l.dateKey)
        .toSet();
    final expenseDates = widget.store.payments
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
      ],
    );

    final detailPane = CalendarDetailPanel(
      store: widget.store,
      selectedTab: _selectedTab,
      selectedDate: _selectedDate,
      reservations: _reservations,
      reminderEnabled: _reminderEnabled,
      onTabChanged: (t) => setState(() => _selectedTab = t),
      onToggleReminder: (id, enabled) {
        setState(() => _reminderEnabled[id] = enabled);
      },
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
          96,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 7, child: SingleChildScrollView(child: calendarPane)),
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
        96,
      ),
      children: [
        calendarPane,
        const SizedBox(height: TdaySpace.s16),
        detailPane,
      ],
    );
  }
}
