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
  final List<String> _history = [];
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
      _history.remove(trimmed);
      _history.insert(0, trimmed);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        final hideAppBar =
            TdayDesktopShellScope.isActive(context) &&
            MediaQuery.sizeOf(context).width >= 1024;
        return Scaffold(
          appBar: hideAppBar
              ? null
              : AppBar(title: const Text('로컬 AI 검색 / 회고')),
          body: TdayStateView(
            mode: ref.watch(uiStateModeProvider),
            emptyTitle: '검색할 기록이 아직 없습니다',
            emptySubtitle: '활동이나 결제 내역이 쌓이면 로컬 RAG 검색을 사용할 수 있습니다.',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1024;
                final mainWorkspace = isWide
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                          const SizedBox(height: TdaySpace.s16),
                          Expanded(
                            child: Scrollbar(
                              child: ListView(
                                padding: const EdgeInsets.only(
                                  bottom: TdaySpace.s16,
                                ),
                                children: [
                                  if (_lastQuery.isNotEmpty) ...[
                                    _QueryGlassBubble(query: _lastQuery),
                                    const SizedBox(height: TdaySpace.s12),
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
                                      onOpenLedger: () =>
                                          context.push(TdayRoute.ledger),
                                    ),
                                  ] else
                                    _EmptyPromptGuide(
                                      chunkCount: _store
                                          .buildLiveSearchCorpus()
                                          .length,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                          TdaySpace.s16,
                          TdaySpace.s16,
                          TdaySpace.s16,
                          TdaySpace.listBottom,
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
                          if (_lastQuery.isNotEmpty) ...[
                            _QueryGlassBubble(query: _lastQuery),
                            const SizedBox(height: TdaySpace.s12),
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
                              onOpenLedger: () =>
                                  context.push(TdayRoute.ledger),
                            ),
                          ] else
                            _EmptyPromptGuide(
                              chunkCount: _store.buildLiveSearchCorpus().length,
                            ),
                        ],
                      );

                if (isWide) {
                  return Padding(
                    padding: const EdgeInsets.all(TdaySpace.s24),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 240,
                          child: _SearchHistorySidebar(
                            history: _history,
                            activeQuery: _lastQuery,
                            onNewQuestion: () => setState(() {
                              _controller.clear();
                              _lastQuery = '';
                              _answer = '';
                              _hits = const [];
                            }),
                            onClearHistory: () => setState(() {
                              _history.clear();
                              _controller.clear();
                              _lastQuery = '';
                              _answer = '';
                              _hits = const [];
                            }),
                            onSelectQuery: _runSearch,
                          ),
                        ),
                        const SizedBox(width: TdaySpace.s16),
                        Expanded(child: mainWorkspace),
                      ],
                    ),
                  );
                }

                return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: double.infinity,
                    ),
                    child: mainWorkspace,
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
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onSubmitted: onSubmitted,
            decoration: InputDecoration(
              hintText: '예: 지난달 성수동 카페에서 쓴 총금액 알려줘',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: cs.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TdayRadius.full),
                borderSide: BorderSide(color: tday.luminousBorder),
              ),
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

class _QueryGlassBubble extends StatelessWidget {
  const _QueryGlassBubble({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s16,
          vertical: TdaySpace.s12,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              tday.sky.withValues(alpha: 0.55),
              tday.lavender.withValues(alpha: 0.55),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tday.luminousBorder, width: 1.5),
        ),
        child: Text(
          query,
          style: tt.bodyLarge?.copyWith(color: tday.authoringCardFg),
        ),
      ),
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
            if (hits.isNotEmpty) ...[
              _AnswerKpiStrip(hits: hits),
              const SizedBox(height: TdaySpace.s12),
            ],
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
    'todo' => '할일·루틴',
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

class _SearchHistorySidebar extends StatelessWidget {
  const _SearchHistorySidebar({
    required this.history,
    this.activeQuery = '',
    required this.onNewQuestion,
    this.onClearHistory,
    required this.onSelectQuery,
  });

  final List<String> history;
  final String activeQuery;
  final VoidCallback onNewQuestion;
  final VoidCallback? onClearHistory;
  final ValueChanged<String> onSelectQuery;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '대화 기록',
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: TdaySpace.s12),
            FilledButton.tonalIcon(
              onPressed: onNewQuestion,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('새 질문'),
            ),
            const SizedBox(height: TdaySpace.s12),
            if (history.isEmpty)
              Text(
                '질문을 입력하면 대화 기록이 여기에 표시됩니다.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              )
            else ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: Scrollbar(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final q in history.take(12))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Material(
                              color: q == activeQuery
                                  ? cs.primaryContainer
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(
                                TdayRadius.lg,
                              ),
                              child: ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: TdaySpace.s8,
                                ),
                                leading: Icon(
                                  Icons.chat_bubble_outline,
                                  size: 16,
                                  color: q == activeQuery
                                      ? cs.onPrimaryContainer
                                      : null,
                                ),
                                title: Text(
                                  q,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.bodySmall?.copyWith(
                                    color: q == activeQuery
                                        ? cs.onPrimaryContainer
                                        : null,
                                    fontWeight: q == activeQuery
                                        ? FontWeight.w700
                                        : null,
                                  ),
                                ),
                                onTap: () => onSelectQuery(q),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (onClearHistory != null) ...[
                const SizedBox(height: TdaySpace.s8),
                TdayAuthoringDestructiveButton(
                  label: '전체 기록 삭제',
                  tooltip: '전체 기록 삭제',
                  onPressed: onClearHistory,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AnswerKpiStrip extends StatelessWidget {
  const _AnswerKpiStrip({required this.hits});

  final List<SearchHit> hits;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final paymentCount = hits
        .where((h) => h.chunk.sourceType == 'payment')
        .length;
    final activityCount = hits
        .where((h) => h.chunk.sourceType == 'activity')
        .length;
    final kpis = [
      (label: '매칭 근거', value: '${hits.length}건'),
      (label: '관련 지출', value: '$paymentCount건'),
      (label: '연관 일과', value: '$activityCount건'),
      (label: '검색 모드', value: '로컬 RAG'),
    ];
    return Row(
      children: [
        for (var i = 0; i < kpis.length; i++) ...[
          if (i > 0) const SizedBox(width: TdaySpace.s8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(TdaySpace.s8),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    kpis[i].label,
                    style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    kpis[i].value,
                    style: tt.labelLarge?.tabular.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
