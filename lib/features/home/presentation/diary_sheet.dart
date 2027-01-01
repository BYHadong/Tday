import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/llm_router.dart';
import '../../../core/services/telemetry_session_coalescer.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../timeline/data/timeline_ai_generator.dart';
import '../data/diary_generator.dart';

/// Home AI 브리핑 / 자동 일기 배너 카드.
class HomeDiaryBriefingCard extends ConsumerWidget {
  const HomeDiaryBriefingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todayKey = DiaryGenerator.dateKeyOf(DateTime.now());
    final isDesktopPlatform =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux);
    final llmConfig = ref.watch(tdayStoreProvider.select((s) => s.llmConfig));
    if (!canUseLlm(llmConfig, isDesktopPlatform: isDesktopPlatform)) {
      return const SizedBox.shrink();
    }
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
              if (canUseLlm(llmConfig, isDesktopPlatform: isDesktopPlatform))
                TextButton.icon(
                  key: const ValueKey('home_ai_timeline_button'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () async {
                    final progress = ValueNotifier<AiProcessProgress>(
                      const AiProcessProgress(
                        percent: 5,
                        stageLabel: 'AI 타임라인 분석 준비 중...',
                      ),
                    );
                    showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => PopScope(
                        canPop: false,
                        child: Dialog(
                          child: Padding(
                            padding: const EdgeInsets.all(TdaySpace.s16),
                            child: ValueListenableBuilder<AiProcessProgress>(
                              valueListenable: progress,
                              builder: (_, p, _) => TdayAiProgressCard(
                                progress: p,
                                title: 'AI 타임라인 자동 작성',
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                    TimelineAiGenerationResult? res;
                    Object? err;
                    try {
                      res = await ref
                          .read(timelineAiGeneratorProvider)
                          .generateForDate(
                            store: ref.read(tdayStoreProvider),
                            localDate: DateTime.now(),
                            alsoGenerateDiary: true,
                            onProgress: (p) => progress.value = p,
                          );
                    } catch (e) {
                      err = e;
                    } finally {
                      if (context.mounted) {
                        Navigator.of(context, rootNavigator: true).pop();
                      }
                      progress.dispose();
                    }
                    if (!context.mounted) return;
                    final msg = ScaffoldMessenger.maybeOf(context);
                    if (err != null) {
                      showTdayMessengerSnackBar(
                        msg,
                        message: 'AI 타임라인 작성 실패: $err',
                      );
                    } else if (res != null) {
                      showTdayMessengerSnackBar(
                        msg,
                        message: res.createdCount > 0
                            ? 'AI 타임라인 ${res.createdCount}건 생성 (${res.engineLabel})'
                            : '분석할 기록이 없거나 기존 수정 일과와 겹칩니다.',
                      );
                    }
                  },
                  icon: const Icon(Icons.auto_awesome, size: 14),
                  label: const Text('AI 타임라인'),
                ),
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
  AiProcessProgress? _progress;
  final _editController = TextEditingController();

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
      _progress = const AiProcessProgress(
        percent: 5,
        stageLabel: 'AI 일기 작성 준비 중...',
      );
    });
    try {
      await ref
          .read(diaryGeneratorProvider)
          .generateForDate(
            store: ref.read(tdayStoreProvider),
            localDate: _selectedDate,
            onProgress: (p) {
              if (mounted) setState(() => _progress = p);
            },
          );
    } catch (e) {
      if (mounted) {
        setState(() => _error = '일기 생성에 실패했습니다: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _generating = false;
          _progress = null;
        });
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
      showTdaySnackBar(context, message: '오늘의 일기를 삭제했습니다.');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final store = ref.watch(tdayStoreProvider);
    final isDesktopPlatform =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux);
    final allowLlm = canUseLlm(
      store.llmConfig,
      isDesktopPlatform: isDesktopPlatform,
    );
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
    final telemetryCount = TelemetrySessionCoalescer.buildCompactDigestForDate(
      store.deviceActivitySessionsForDate(dayStart),
      dayStart,
    ).length;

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
      submitLabel: _editing
          ? '일기 저장'
          : (!allowLlm ? '닫기' : (diary == null ? '일기 생성' : '다시 생성')),
      onSubmit: _editing
          ? () => _saveEdit(diary)
          : (!allowLlm
                ? () => Navigator.of(context).pop()
                : (_generating ? null : _generate)),
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.analytics_outlined,
          title: '3축 데이터 요약 (일과 · 루틴 · 지출)',
          badgeText: telemetryCount > 0
              ? '$dateKey · 시스템 로그 $telemetryCount건'
              : dateKey,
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
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: TdaySpace.s12),
                  child: TdayAiProgressCard(
                    progress:
                        _progress ??
                        const AiProcessProgress(
                          percent: 10,
                          stageLabel: 'AI 일기 작성 준비 중...',
                        ),
                    title: 'AI 일기 작성 중',
                  ),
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
