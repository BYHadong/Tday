import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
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
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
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

  @override
  Widget build(BuildContext context) {
    final dateKey = DiaryGenerator.dateKeyOf(_selectedDate);
    final diary = ref.watch(
      tdayStoreProvider.select((s) => s.diaryForDate(dateKey)),
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          TdaySpace.s16,
          TdaySpace.s16,
          TdaySpace.s16,
          TdaySpace.s16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '이전 날짜',
                  icon: const Icon(Icons.chevron_left),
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
                Expanded(
                  child: Text(
                    '$dateKey 자동 일기',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: '다음 날짜',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _generating
                      ? null
                      : () => setState(() {
                          _selectedDate = _selectedDate.add(
                            const Duration(days: 1),
                          );
                          _editing = false;
                          _error = null;
                        }),
                ),
              ],
            ),
            if (diary != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s8,
                children: [
                  Chip(label: Text('엔진: ${diary.engine}')),
                  if (diary.isUserEdited) const Chip(label: Text('수정됨')),
                ],
              ),
            ],
            const SizedBox(height: TdaySpace.s12),
            if (_generating)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: TdaySpace.s24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (_editing)
              TextField(
                controller: _editController,
                maxLines: 8,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '일기 내용 편집',
                ),
              )
            else if (diary == null)
              const Text('아직 생성된 일기가 없습니다. 아래 버튼을 눌러 오늘의 일기를 생성해 보세요.')
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: SingleChildScrollView(child: Text(diary.text)),
              ),
            const SizedBox(height: TdaySpace.s16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_editing) ...[
                  TextButton(
                    onPressed: () => setState(() => _editing = false),
                    child: const Text('취소'),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  FilledButton(
                    onPressed: () => _saveEdit(diary),
                    child: const Text('저장'),
                  ),
                ] else ...[
                  if (diary != null)
                    TextButton(
                      onPressed: _generating
                          ? null
                          : () {
                              _editController.text = diary.text;
                              setState(() => _editing = true);
                            },
                      child: const Text('편집'),
                    ),
                  const SizedBox(width: TdaySpace.s8),
                  FilledButton(
                    onPressed: _generating ? null : _generate,
                    child: Text(diary == null ? '일기 생성' : '다시 생성'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
