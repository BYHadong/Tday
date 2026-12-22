import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../data/diary_generator.dart';

/// Home AI 브리핑 / 자동 일기 배너 카드.
class HomeDiaryBriefingCard extends ConsumerWidget {
  const HomeDiaryBriefingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todayKey = DiaryGenerator.dateKeyOf(DateTime.now());
    final diary = ref.watch(
      tdayStoreProvider.select((s) => s.diaryForDate(todayKey)),
    );

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        onTap: () => showTdayAuthoringModal<void>(
          context: context,
          builder: (_) => DiaryDetailSheet(initialDate: DateTime.now()),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s12,
            vertical: TdaySpace.s8,
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_stories_outlined, size: 18),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: Text(
                  diary?.text ?? '오늘의 AI 브리핑 · 자동 일기',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Text(
                diary != null ? diary.engine : '일기 생성',
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Diary sheet with date navigation, generate/regenerate, edit/save.
class DiaryDetailSheet extends ConsumerStatefulWidget {
  const DiaryDetailSheet({super.key, required this.initialDate});

  final DateTime initialDate;

  @override
  ConsumerState<DiaryDetailSheet> createState() => _DiaryDetailSheetState();
}

class _DiaryDetailSheetState extends ConsumerState<DiaryDetailSheet> {
  late DateTime _selectedDate;
  bool _generating = false;
  bool _editing = false;
  String? _error;
  String _selectedMood = '좋음';
  final _editController = TextEditingController();

  static const _moodOptions = [
    TdayAuthoringIconTileOption(value: '좋음', label: '좋음', emoji: '😊'),
    TdayAuthoringIconTileOption(
      value: '열정 · 몰입',
      label: '열정 · 몰입',
      emoji: '🔥',
    ),
    TdayAuthoringIconTileOption(
      value: '평온 · 여유',
      label: '평온 · 여유',
      emoji: '🌿',
    ),
    TdayAuthoringIconTileOption(
      value: '피곤 · 휴식',
      label: '피곤 · 휴식',
      emoji: '🌙',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
  }

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _error = null;
      _editing = false;
    });
    try {
      await ref
          .read(diaryGeneratorProvider)
          .generateForDate(
            store: ref.read(tdayStoreProvider),
            localDate: _selectedDate,
          );
    } catch (e) {
      if (mounted) {
        setState(() => _error = '일기 생성에 실패했습니다: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _generating = false);
      }
    }
  }

  void _saveEdit(DailyDiary? existing) {
    final dateKey = DiaryGenerator.dateKeyOf(_selectedDate);
    final text = _editController.text.trim();
    if (text.isEmpty) return;
    ref
        .read(tdayStoreProvider)
        .saveDailyDiary(
          DailyDiary(
            dateKey: dateKey,
            text: text,
            engine: existing?.engine ?? '직접 작성',
            model: existing?.model ?? 'manual',
            createdAtUtc: DateTime.now().toUtc(),
            isUserEdited: true,
          ),
        );
    setState(() => _editing = false);
  }

  void _deleteDiary(String dateKey) {
    ref.read(tdayStoreProvider).deleteDailyDiary(dateKey);
    setState(() => _editing = false);
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(const SnackBar(content: Text('오늘의 일기를 삭제했습니다.')));
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final store = ref.watch(tdayStoreProvider);
    final dateKey = DiaryGenerator.dateKeyOf(_selectedDate);
    final diary = store.diaryForDate(dateKey);

    final dayStart = _selectedDate;
    final dayEnd = dayStart.add(const Duration(days: 1));
    final dayBlocks = store.activities.where((a) {
      final s = a.startUtc.toLocal();
      final e = a.endUtc.toLocal();
      return e.isAfter(dayStart) && s.isBefore(dayEnd);
    }).toList();
    final totalMinutes = dayBlocks.fold<int>(
      0,
      (sum, b) => sum + b.durationMinutes,
    );
    final habits = store.todos.where((t) => t.type == TodoType.habit).toList();
    final completedHabits = habits.where((h) => h.isCompleted).length;
    final daySpend = store.payments
        .where((p) {
          final l = p.timestampUtc.toLocal();
          return !p.isCancelled && !l.isBefore(dayStart) && l.isBefore(dayEnd);
        })
        .fold<int>(0, (sum, p) => sum + p.effectiveAmount);

    return TdayAuthoringShell(
      heroIcon: Icons.auto_stories_rounded,
      title: '오늘의 AI 일기 편집 · 삭제',
      subtitle: '3축 데이터를 바탕으로 생성된 일기를 수정하거나 삭제합니다',
      headerTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '이전 날짜',
            icon: Icon(Icons.chevron_left, color: tday.authoringHeaderFg),
            onPressed: _generating
                ? null
                : () => setState(() {
                    _selectedDate = _selectedDate.subtract(
                      const Duration(days: 1),
                    );
                    _editing = false;
                    _error = null;
                  }),
          ),
          IconButton(
            tooltip: '다음 날짜',
            icon: Icon(Icons.chevron_right, color: tday.authoringHeaderFg),
            onPressed: _generating
                ? null
                : () => setState(() {
                    _selectedDate = _selectedDate.add(const Duration(days: 1));
                    _editing = false;
                    _error = null;
                  }),
          ),
        ],
      ),
      leadingFooterAction: (!_editing && diary != null)
          ? TdayAuthoringDestructiveButton(
              label: '일기 삭제',
              tooltip: '일기 삭제',
              onPressed: _generating ? null : () => _deleteDiary(dateKey),
            )
          : null,
      cancelLabel: _editing ? '취소' : '닫기',
      onCancel: _editing
          ? () => setState(() => _editing = false)
          : () => Navigator.of(context).pop(),
      submitLabel: _editing ? '일기 저장' : (diary == null ? '일기 생성' : '다시 생성'),
      onSubmit: _editing
          ? () => _saveEdit(diary)
          : (_generating ? null : _generate),
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.analytics_outlined,
          title: '3축 데이터 요약 (일과 · 루틴 · 지출)',
          badgeText: dateKey,
          child: Row(
            children: [
              Expanded(
                child: _ThreeAxisMiniCard(
                  label: '집중 일과',
                  value: formatDurationMinutes(totalMinutes),
                  sub: '${dayBlocks.length}개 블록',
                  bg: tday.sky.withValues(alpha: 0.45),
                  border: cs.primary.withValues(alpha: 0.3),
                  fg: cs.primary,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: _ThreeAxisMiniCard(
                  label: '루틴 달성',
                  value: '$completedHabits / ${habits.length} 완료',
                  sub: '오늘 루틴',
                  bg: tday.mint.withValues(alpha: 0.45),
                  border: tday.success.withValues(alpha: 0.3),
                  fg: tday.success,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: _ThreeAxisMiniCard(
                  label: '오늘 지출',
                  value: formatKrw(daySpend),
                  sub: '실부담 기준',
                  bg: tday.lavender.withValues(alpha: 0.45),
                  border: cs.tertiary.withValues(alpha: 0.3),
                  fg: cs.tertiary,
                ),
              ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.edit_note_outlined,
          title: _editing ? '일기 내용 편집' : 'AI 초안 일기 내용',
          trailing: (!_editing && diary != null)
              ? TextButton.icon(
                  onPressed: _generating
                      ? null
                      : () {
                          _editController.text = diary.text;
                          setState(() => _editing = true);
                        },
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('편집'),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_generating)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: TdaySpace.s24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Text(_error!, style: TextStyle(color: cs.error))
              else if (_editing)
                TextField(
                  controller: _editController,
                  maxLines: 6,
                  decoration: TdayAuthoringInputDecoration.of(
                    context,
                    hintText: '일기 내용을 입력하세요',
                  ),
                )
              else if (diary == null)
                const Text('아직 생성된 일기가 없습니다. 아래 버튼을 눌러 오늘의 일기를 생성해 보세요.')
              else
                Container(
                  padding: const EdgeInsets.all(TdaySpace.s12),
                  decoration: BoxDecoration(
                    color: tday.authoringFieldBg,
                    borderRadius: BorderRadius.circular(TdayRadius.lg),
                    border: Border.all(color: cs.primary, width: 1.25),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: SingleChildScrollView(
                      child: Text(diary.text, style: tt.bodyMedium),
                    ),
                  ),
                ),
              const SizedBox(height: TdaySpace.s12),
              const TdayAiConfidenceShieldBar(label: '요약 신뢰도', percent: 98),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.sentiment_satisfied_outlined,
          title: '오늘의 기분 & 컨디션 기록',
          child: TdayAuthoringIconTileRow<String>(
            options: _moodOptions,
            selected: _selectedMood,
            onSelected: (v) => setState(() => _selectedMood = v),
          ),
        ),
      ],
    );
  }
}

class _ThreeAxisMiniCard extends StatelessWidget {
  const _ThreeAxisMiniCard({
    required this.label,
    required this.value,
    required this.sub,
    required this.bg,
    required this.border,
    required this.fg,
  });

  final String label;
  final String value;
  final String sub;
  final Color bg;
  final Color border;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(TdaySpace.s12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelSmall?.copyWith(color: tday.authoringCardMutedFg),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.titleSmall?.tabular.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelSmall?.copyWith(color: tday.authoringCardMutedFg),
          ),
        ],
      ),
    );
  }
}
