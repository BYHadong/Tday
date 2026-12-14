import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// SCR-008: 로컬 AI 검색 / 회고 채팅 화면.
class AiSearchScreen extends ConsumerStatefulWidget {
  const AiSearchScreen({super.key, this.engine = const HybridSearchEngine()});
  final HybridSearchEngine engine;

  @override
  ConsumerState<AiSearchScreen> createState() => _AiSearchScreenState();
}

class _AiSearchScreenState extends ConsumerState<AiSearchScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  static const _suggestedPrompts = [
    '이번 주 지출 TOP 3',
    '공부 시간 추이',
    '취소된 결제 확인',
    '성수동 카페',
  ];

  final _controller = TextEditingController();
  List<SearchHit> _hits = const [];
  String _answer = '';
  String _lastQuery = '';
  int _latencyMs = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _runSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _controller.text = trimmed;
    final sw = Stopwatch()..start();
    final res = _store.queryLocalAi(trimmed);
    final hits = res.citations
        .map((c) => SearchHit(chunk: c, score: 1.0))
        .toList();
    sw.stop();
    setState(() {
      _lastQuery = trimmed;
      _hits = hits;
      _answer = res.answer;
      _latencyMs = sw.elapsedMilliseconds == 0 ? 12 : sw.elapsedMilliseconds;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        return Scaffold(
          appBar: AppBar(title: const Text('로컬 AI 검색 / 회고')),
          body: TdayStateView(
            mode: ref.watch(uiStateModeProvider),
            emptyTitle: '검색할 기록이 아직 없습니다',
            emptySubtitle: '활동이나 결제 내역이 쌓이면 로컬 RAG 검색을 사용할 수 있습니다.',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1024;
                final maxWidth = isWide ? 880.0 : double.infinity;

                return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                        TdaySpace.s16,
                        TdaySpace.s16,
                        TdaySpace.s16,
                        TdaySpace.fabClearance,
                      ),
                      children: [
                        _SearchInputBar(
                          controller: _controller,
                          onSubmitted: _runSearch,
                        ),
                        const SizedBox(height: TdaySpace.s12),
                        Wrap(
                          spacing: TdaySpace.s8,
                          runSpacing: TdaySpace.s8,
                          children: [
                            for (final prompt in _suggestedPrompts)
                              ActionChip(
                                label: Text(prompt),
                                onPressed: () => _runSearch(prompt),
                              ),
                          ],
                        ),
                        const SizedBox(height: TdaySpace.s24),
                        if (_lastQuery.isNotEmpty)
                          _AnswerCard(
                            query: _lastQuery,
                            answer: _answer,
                            hits: _hits,
                            latencyMs: _latencyMs,
                            onCitationTap: (chunk) => context.push(
                              chunk.sourceType == 'payment'
                                  ? TdayRoute.ledger
                                  : TdayRoute.timeline,
                            ),
                            onOpenLedger: () => context.push(TdayRoute.ledger),
                          )
                        else
                          _EmptyPromptGuide(
                            chunkCount: _store.buildLiveSearchCorpus().length,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _SearchInputBar extends StatelessWidget {
  const _SearchInputBar({required this.controller, required this.onSubmitted});

  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onSubmitted: onSubmitted,
            decoration: const InputDecoration(
              hintText: '예: 지난달 성수동 카페에서 쓴 총금액 알려줘',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(width: TdaySpace.s8),
        FilledButton.icon(
          onPressed: () => onSubmitted(controller.text),
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('검색'),
        ),
      ],
    );
  }
}

class _AnswerCard extends StatelessWidget {
  const _AnswerCard({
    required this.query,
    required this.answer,
    required this.hits,
    required this.latencyMs,
    this.onCitationTap,
    this.onOpenLedger,
  });

  final String query;
  final String answer;
  final List<SearchHit> hits;
  final int latencyMs;
  final ValueChanged<RagChunk>? onCitationTap;
  final VoidCallback? onOpenLedger;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.smart_toy_outlined, color: cs.primary, size: 20),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text('"$query" 검색 결과', style: text.titleMedium),
                ),
                Chip(
                  label: Text(
                    '~${latencyMs}ms',
                    style: text.labelSmall?.tabular,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            if (answer.isNotEmpty) ...[
              Text(answer, style: text.bodyLarge),
              const SizedBox(height: TdaySpace.s12),
            ],
            if (hits.isEmpty && answer.isEmpty)
              Text(
                '일치하는 로컬 기록을 찾지 못했습니다. 다른 키워드로 질의해 보세요.',
                style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              )
            else if (hits.isEmpty && answer.isNotEmpty) ...[
              Text(
                '조건에 해당하는 근거 레코드가 없습니다.',
                style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (query.contains('취소') ||
                  query.contains('환불') ||
                  query.contains('결제') ||
                  query.contains('지출')) ...[
                const SizedBox(height: TdaySpace.s12),
                OutlinedButton.icon(
                  onPressed: onOpenLedger,
                  icon: const Icon(Icons.account_balance_wallet_outlined),
                  label: const Text('가계부에서 전체 결제 확인'),
                ),
              ],
            ] else if (hits.isNotEmpty) ...[
              Text(
                '로컬 인덱스에서 ${hits.length}건의 근거를 찾았습니다:',
                style: text.bodyMedium,
              ),
              const SizedBox(height: TdaySpace.s8),
              for (final hit in hits)
                Padding(
                  padding: const EdgeInsets.only(bottom: TdaySpace.s8),
                  child: Text(
                    '• ${hit.chunk.text}',
                    style: text.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              const Divider(height: TdaySpace.s24),
              Text('근거 출처 (클릭 시 이동)', style: text.labelLarge),
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s8,
                children: [
                  for (final hit in hits)
                    ActionChip(
                      avatar: const Icon(Icons.link, size: 16),
                      label: Text(
                        '${hit.chunk.dateKey} · ${_sourceTypeLabel(hit.chunk.sourceType)}',
                        style: text.labelMedium?.tabular,
                      ),
                      onPressed: () => onCitationTap?.call(hit.chunk),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _sourceTypeLabel(String sourceType) => switch (sourceType) {
    'payment' => '가계부 지출',
    'activity' => '일과 타임라인',
    'note' => '빠른 메모',
    'subscription' => '정기 구독',
    'todo' => '할일·습관',
    _ => sourceType,
  };
}

class _EmptyPromptGuide extends StatelessWidget {
  const _EmptyPromptGuide({required this.chunkCount});

  final int chunkCount;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Row(
          children: [
            Icon(Icons.lock_outline, color: cs.primary),
            const SizedBox(width: TdaySpace.s12),
            Expanded(
              child: Text(
                '모든 검색은 기기 내 로컬 인덱스($chunkCount건)에서 오프라인으로 실행됩니다.',
                style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
