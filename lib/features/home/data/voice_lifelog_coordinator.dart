// ignore_for_file: prefer_initializing_formals
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/pc_audio_vault.dart';
import '../../../core/platform/whisper_stt_service.dart';
import '../../timeline/data/timeline_ai_generator.dart';
import 'diary_generator.dart';

/// Orchestrates the PC-side voice lifelog pipeline:
/// encrypted vault seal -> `:42818` local STT -> `VoiceSyncState.transcribed`
/// -> automatic 00~24h `DailyDiary` synthesis.
class VoiceLifelogCoordinator {
  VoiceLifelogCoordinator({
    required TdayStore store,
    required PcAudioVault vault,
    required WhisperSttService stt,
    required DiaryGenerator diaryGenerator,
    TimelineAiGenerator? timelineAiGenerator,
    DateTime Function()? clock,
  }) : _store = store,
       _vault = vault,
       _stt = stt,
       _diaryGenerator = diaryGenerator,
       _timelineAiGenerator = timelineAiGenerator,
       _clock = clock ?? (() => DateTime.now().toUtc());

  final TdayStore _store;
  final PcAudioVault _vault;
  final WhisperSttService _stt;
  final DiaryGenerator _diaryGenerator;
  final TimelineAiGenerator? _timelineAiGenerator;
  final DateTime Function() _clock;

  /// Seals [rawAudioBytes] encrypted at rest, runs `:42818` STT, and triggers
  /// `DailyDiary` synthesis. If `:42818` is offline, keeps `syncedToPc` and
  /// leaves `transcribedAtUtc == null` (Priority 1 preserves raw audio).
  Future<VoiceCaptureChunk> processIncomingChunk({
    required VoiceCaptureChunk chunk,
    required Uint8List rawAudioBytes,
  }) async {
    final actualSha = await _vault.sealChunk(
      chunkId: chunk.id,
      rawAudioBytes: rawAudioBytes,
      expectedSha256: chunk.audioSha256.isNotEmpty ? chunk.audioSha256 : null,
    );

    var current = chunk.copyWith(
      audioSha256: actualSha,
      audioByteSize: rawAudioBytes.length,
      syncState: VoiceSyncState.syncedToPc,
      updatedAtUtc: _clock(),
    );
    _store.upsertVoiceChunk(current);

    final sttResult = await _stt.transcribe(
      audioBytes: rawAudioBytes,
      filename: '${chunk.id}.opus',
    );
    if (!sttResult.isAvailable) {
      // :42818 offline — do NOT fake transcribedAtUtc; Priority 1 preserves audio.
      return current;
    }

    final now = _clock();
    final localDate = chunk.startedAtUtc.toLocal();
    final dateKey = DiaryGenerator.dateKeyOf(localDate);
    for (var i = 0; i < sttResult.segments.length; i++) {
      final seg = sttResult.segments[i];
      _store.upsertVoiceTranscript(
        VoiceTranscriptSegment(
          id: '${chunk.id}_seg_$i',
          chunkId: chunk.id,
          dateKey: dateKey,
          startedAtUtc: chunk.startedAtUtc.add(
            Duration(milliseconds: seg.startMs),
          ),
          endedAtUtc: chunk.startedAtUtc.add(Duration(milliseconds: seg.endMs)),
          startOffsetMs: seg.startMs,
          endOffsetMs: seg.endMs,
          text: seg.text,
          avgLogProb: seg.avgLogProb,
          noSpeechProb: seg.noSpeechProb,
          updatedAtUtc: now,
        ),
      );
    }

    _store.markVoiceChunkTranscribed(chunk.id, now);
    current =
        _store.voiceChunks.where((c) => c.id == chunk.id).firstOrNull ??
        current.copyWith(
          transcribedAtUtc: now,
          syncState: VoiceSyncState.transcribed,
          updatedAtUtc: now,
        );

    await _timelineAiGenerator?.generateForDate(
      store: _store,
      localDate: localDate,
    );
    await _diaryGenerator.generateForDate(store: _store, localDate: localDate);
    return current;
  }

  /// Retries STT transcription for chunks that arrived while `:42818` was offline.
  Future<int> retryPendingTranscriptions() async {
    final online = await _stt.checkSttServerOnline();
    if (!online) return 0;

    final pending = _store.voiceChunks
        .where(
          (c) =>
              !c.isDeleted &&
              c.transcribedAtUtc == null &&
              c.syncState == VoiceSyncState.syncedToPc,
        )
        .toList();
    var completed = 0;
    final touchedDates = <DateTime>{};

    for (final chunk in pending) {
      final bytes = await _vault.unsealChunkBytes(chunk.id);
      if (bytes == null || bytes.isEmpty) continue;
      final sttResult = await _stt.transcribe(
        audioBytes: bytes,
        filename: '${chunk.id}.opus',
      );
      if (!sttResult.isAvailable) break;

      final now = _clock();
      final localDate = chunk.startedAtUtc.toLocal();
      final dateKey = DiaryGenerator.dateKeyOf(localDate);
      for (var i = 0; i < sttResult.segments.length; i++) {
        final seg = sttResult.segments[i];
        _store.upsertVoiceTranscript(
          VoiceTranscriptSegment(
            id: '${chunk.id}_seg_$i',
            chunkId: chunk.id,
            dateKey: dateKey,
            startedAtUtc: chunk.startedAtUtc.add(
              Duration(milliseconds: seg.startMs),
            ),
            endedAtUtc: chunk.startedAtUtc.add(
              Duration(milliseconds: seg.endMs),
            ),
            startOffsetMs: seg.startMs,
            endOffsetMs: seg.endMs,
            text: seg.text,
            avgLogProb: seg.avgLogProb,
            noSpeechProb: seg.noSpeechProb,
            updatedAtUtc: now,
          ),
        );
      }
      _store.markVoiceChunkTranscribed(chunk.id, now);
      touchedDates.add(
        DateTime(localDate.year, localDate.month, localDate.day),
      );
      completed++;
    }

    for (final d in touchedDates) {
      await _timelineAiGenerator?.generateForDate(store: _store, localDate: d);
      await _diaryGenerator.generateForDate(store: _store, localDate: d);
    }
    return completed;
  }
}

final voiceLifelogCoordinatorProvider = Provider<VoiceLifelogCoordinator>((
  ref,
) {
  return VoiceLifelogCoordinator(
    store: ref.watch(tdayStoreProvider),
    vault: ref.watch(pcAudioVaultProvider),
    stt: ref.watch(whisperSttServiceProvider),
    diaryGenerator: ref.watch(diaryGeneratorProvider),
    timelineAiGenerator: ref.watch(timelineAiGeneratorProvider),
  );
});
