import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/whisper_stt_service.dart';
import '../../../theme/tday_theme.dart';
import '../../home/data/voice_lifelog_coordinator.dart';

/// Displays the PC-side Watch -> Phone -> PC voice STT pipeline status.
class WatchVoicePipelineCard extends ConsumerStatefulWidget {
  const WatchVoicePipelineCard({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<WatchVoicePipelineCard> createState() =>
      _WatchVoicePipelineCardState();
}

class _WatchVoicePipelineCardState
    extends ConsumerState<WatchVoicePipelineCard> {
  bool? _sttOnline;
  bool _checking = false;
  bool _retrying = false;
  bool _showTranscripts = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_checkServer);
  }

  Future<void> _checkServer() async {
    if (_checking) return;
    setState(() => _checking = true);
    final online = await ref
        .read(whisperSttServiceProvider)
        .checkSttServerOnline();
    if (!mounted) return;
    setState(() {
      _sttOnline = online;
      _checking = false;
    });
  }

  Future<void> _retryPending() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    final count = await ref
        .read(voiceLifelogCoordinatorProvider)
        .retryPendingTranscriptions();
    final online = await ref
        .read(whisperSttServiceProvider)
        .checkSttServerOnline();
    if (!mounted) return;
    setState(() {
      _sttOnline = online;
      _retrying = false;
    });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          online
              ? (count > 0 ? '대기 음성 $count건을 전사했습니다.' : '전사할 대기 음성이 없습니다.')
              : 'Whisper STT 서버(127.0.0.1:42818)가 오프라인입니다.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(tdayStoreProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final activeChunks = store.voiceChunks.where((c) => !c.isDeleted).toList();
    final pendingCount = activeChunks
        .where(
          (c) =>
              c.transcribedAtUtc == null &&
              c.syncState == VoiceSyncState.syncedToPc,
        )
        .length;
    final transcribedCount = activeChunks
        .where((c) => c.transcribedAtUtc != null)
        .length;
    final transcripts =
        store.voiceTranscripts.where((s) => !s.isDeleted).toList()
          ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));

    final statusColor = _sttOnline == true
        ? context.tdayColors.success
        : (_sttOnline == false ? cs.error : cs.onSurfaceVariant);
    final statusLabel = _sttOnline == true
        ? 'STT 서버 온라인 (:42818)'
        : (_sttOnline == false ? 'STT 서버 오프라인 (:42818)' : 'STT 서버 확인 중...');

    return Card(
      child: Padding(
        padding: EdgeInsets.all(widget.compact ? TdaySpace.s12 : TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.watch_outlined, size: 18, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    '워치 음성 파이프라인',
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(TdayRadius.full),
                  ),
                  child: Text(
                    statusLabel,
                    style: tt.labelSmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            Text(
              '전체 ${activeChunks.length}건 · 전사 대기 (syncedToPc) $pendingCount건 · 전사 완료 (transcribed) $transcribedCount건',
              style: tt.bodySmall?.tabular.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: TdaySpace.s4),
            Text(
              '전사된 음성은 AI 타임라인 자동 작성에 반영됩니다.',
              style: tt.labelSmall?.copyWith(color: cs.primary),
            ),
            if (transcripts.isNotEmpty) ...[
              const SizedBox(height: TdaySpace.s8),
              InkWell(
                borderRadius: BorderRadius.circular(TdayRadius.sm),
                onTap: () =>
                    setState(() => _showTranscripts = !_showTranscripts),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        _showTranscripts
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '전사된 음성 문장 (${transcripts.length}건)',
                        style: tt.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_showTranscripts)
                Container(
                  constraints: const BoxConstraints(maxHeight: 140),
                  padding: const EdgeInsets.all(TdaySpace.s8),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final seg in transcripts) ...[
                          Text(
                            '${_hhmm(seg.startedAtUtc.toLocal())} · ${seg.text}',
                            style: tt.bodySmall?.tabular,
                          ),
                          const SizedBox(height: 4),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: TdaySpace.s8),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s4,
              children: [
                OutlinedButton.icon(
                  onPressed: _checking ? null : _checkServer,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('상태 새로고침'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _retrying ? null : _retryPending,
                  icon: const Icon(Icons.graphic_eq, size: 16),
                  label: Text(_retrying ? '전사 중...' : '미전사 파일 일괄 전사'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}
