import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_backup/google_drive_audio_relay.dart';
import 'package:tday/core/platform/pc_audio_vault.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/core/platform/whisper_stt_service.dart';
import 'package:tday/features/home/data/diary_generator.dart';
import 'package:tday/features/home/data/voice_lifelog_coordinator.dart';
import 'package:tday/features/pairing/data/collected_data_ingest.dart';
import 'package:tday/features/pairing/data/lan_client_controller.dart';
import 'package:tday/features/pairing/data/lan_hub_controller.dart';
import 'package:tday/features/pairing/data/lan_providers.dart';
import 'package:tday/features/pairing/domain/pairing_secrets.dart';

class _InMemoryDriveAudioRelayTarget implements GoogleDriveAudioRelayTarget {
  final Map<String, Uint8List> files = {};
  final List<String> deletedIds = [];

  @override
  Future<List<DriveAudioInboxEntry>> listInbox() async {
    return files.keys
        .map(
          (id) => DriveAudioInboxEntry(
            fileId: 'drive_$id',
            fileName: '$id.opus.enc',
            chunkId: id,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> uploadEncrypted(String chunkId, Uint8List encryptedBytes) async {
    files[chunkId] = Uint8List.fromList(encryptedBytes);
  }

  @override
  Future<Uint8List?> downloadEncrypted(String fileId) async {
    final id = fileId.replaceFirst('drive_', '');
    return files[id];
  }

  @override
  Future<void> deleteInboxFile(String fileId) async {
    deletedIds.add(fileId);
    final id = fileId.replaceFirst('drive_', '');
    files.remove(id);
  }
}

class _LoopbackAudioLanService implements LanSyncService {
  _LoopbackAudioLanService(this.name);

  final String name;
  final LanSyncService _inner = createLanSyncService();

  @override
  int get boundPort => _inner.boundPort;
  @override
  bool get isRunning => _inner.isRunning;
  @override
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    required LanRequestHandler handler,
  }) => _inner.startServer(preferredPort: 0, handler: handler);
  @override
  Future<void> stopServer() => _inner.stopServer();
  @override
  Future<LanPairGrant> requestPairing({
    required Uri hubUri,
    required LanPairRequest request,
  }) => _inner.requestPairing(hubUri: hubUri, request: request);
  @override
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri hubUri,
    required String authToken,
    required Map<String, Object?> payload,
  }) => _inner.sendSyncPayload(
    hubUri: hubUri,
    authToken: authToken,
    payload: payload,
  );
  @override
  Future<List<String>> findMissingAudioChunks({
    required Uri hubUri,
    required String authToken,
    required List<String> chunkIds,
  }) => _inner.findMissingAudioChunks(
    hubUri: hubUri,
    authToken: authToken,
    chunkIds: chunkIds,
  );
  @override
  Future<Map<String, Object?>> uploadAudioChunk({
    required Uri hubUri,
    required String authToken,
    required String chunkId,
    required String audioSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
  }) => _inner.uploadAudioChunk(
    hubUri: hubUri,
    authToken: authToken,
    chunkId: chunkId,
    audioSha256: audioSha256,
    meta: meta,
    bytes: bytes,
  );
  @override
  Future<List<String>> listLanAddresses() async => const ['127.0.0.1'];
  @override
  Future<String> localDeviceName() async => name;
  @override
  Future<LanDiagnostics> runDiagnostics({
    int port = kTdayDefaultLanPort,
    Uri? peerUri,
  }) => _inner.runDiagnostics(port: port, peerUri: peerUri);
}

void main() {
  test('E2E: Phone chunk -> LAN :42817 binary upload -> :42818 Whisper STT -> Auto DailyDiary -> Phone receives diary & transcribedAtUtc', () async {
    final tempVaultDir = await Directory.systemTemp.createTemp(
      'tday_pc_vault_',
    );
    final whisperServer = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() async {
      await whisperServer.close(force: true);
      if (await tempVaultDir.exists()) {
        await tempVaultDir.delete(recursive: true);
      }
    });

    whisperServer.listen((req) async {
      await req.drain<void>();
      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'segments': [
              {
                'start': 0.0,
                'end': 4.5,
                'text': '성수동 카페에서 아이스 아메리카노 마시며 회의했다.',
                'no_speech_prob': 0.05,
                'avg_logprob': -0.2,
              },
              {
                'start': 4.5,
                'end': 6.0,
                'text': '구독과 좋아요 부탁드립니다',
                'no_speech_prob': 0.1,
              },
              {
                'start': 6.0,
                'end': 8.0,
                'text': '무음 구간 환각',
                'no_speech_prob': 0.85,
              },
            ],
          }),
        );
      await req.response.close();
    });

    final pcStore = TdayStore(clock: () => DateTime.utc(2026, 12, 24, 14, 0));
    pcStore.updateLlmConfig(const LlmConfig(endpointUrl: 'http://127.0.0.1:9'));
    final phoneStore = TdayStore(
      clock: () => DateTime.utc(2026, 12, 24, 14, 0),
    );
    final pcVault = PcAudioVault(
      secretStore: InMemorySecretStore(),
      directory: tempVaultDir,
    );
    final whisper = WhisperSttService(
      baseUrl: 'http://127.0.0.1:${whisperServer.port}',
    );
    final phoneBridge = SimulatedCollectorBridge();

    final rawOpus = Uint8List.fromList(utf8.encode('OggS-mock-opus-audio-1'));
    final audioSha = VoiceDeletionPolicy.sha256Hex(rawOpus);
    final startedAt = DateTime.utc(2026, 12, 24, 5, 30);
    phoneBridge.seedVoiceChunk({
      'chunkId': 'chunk_001',
      'sessionId': 'sess_1',
      'chunkSeq': 0,
      'captureMode': 'vad',
      'startedAtUtcMs': startedAt.millisecondsSinceEpoch,
      'durationMs': 4500,
      'byteSize': rawOpus.length,
      'audioByteSize': rawOpus.length,
      'audioSha256': audioSha,
      'sha256': audioSha,
      'keyVersion': 1,
      'epoch': 1,
      'syncState': 'onPhone',
    }, rawOpus);

    final pcContainer = ProviderContainer(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(pcStore),
        lanSyncServiceProvider.overrideWithValue(
          _LoopbackAudioLanService('PC'),
        ),
        pairingSecretsProvider.overrideWithValue(
          PairingSecrets(random: Random(7)),
        ),
        lanClockProvider.overrideWithValue(
          () => DateTime.utc(2026, 12, 24, 14),
        ),
        collectorBridgeProvider.overrideWithValue(SimulatedCollectorBridge()),
        pcAudioVaultProvider.overrideWithValue(pcVault),
        whisperSttServiceProvider.overrideWithValue(whisper),
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
      ],
    );
    final phoneContainer = ProviderContainer(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(phoneStore),
        lanSyncServiceProvider.overrideWithValue(
          _LoopbackAudioLanService('Phone'),
        ),
        pairingSecretsProvider.overrideWithValue(
          PairingSecrets(random: Random(11)),
        ),
        lanClockProvider.overrideWithValue(
          () => DateTime.utc(2026, 12, 24, 14),
        ),
        collectorBridgeProvider.overrideWithValue(phoneBridge),
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
      ],
    );
    addTearDown(pcContainer.dispose);
    addTearDown(phoneContainer.dispose);

    final hub = pcContainer.read(lanHubProvider.notifier);
    await hub.start();
    addTearDown(() => pcContainer.read(lanSyncServiceProvider).stopServer());
    final payload = pcContainer.read(lanHubProvider).pairingPayload!;

    final client = phoneContainer.read(lanClientProvider.notifier);
    expect(await client.pair(payload), isA<LanPaired>());

    final syncOutcome = await client.syncNow();
    expect(syncOutcome, isA<LanSynced>());

    // PC vault sealed encrypted chunk on disk (different from raw plaintext)
    expect(await pcVault.hasChunk('chunk_001'), isTrue);
    final unsealed = await pcVault.unsealChunkBytes('chunk_001');
    expect(unsealed, equals(rawOpus));

    // Korean hallucination + no_speech_prob > 0.6 filtered out
    expect(pcStore.voiceTranscripts.length, 1);
    expect(pcStore.voiceTranscripts.first.text, '성수동 카페에서 아이스 아메리카노 마시며 회의했다.');

    // PC chunk marked transcribed & Auto DailyDiary generated + propagated to Phone
    final pcChunk = pcStore.voiceChunks.firstWhere((c) => c.id == 'chunk_001');
    expect(pcChunk.transcribedAtUtc, isNotNull);
    expect(pcChunk.syncState, VoiceSyncState.transcribed);

    final dateKey = DiaryGenerator.dateKeyOf(startedAt.toLocal());
    final phoneDiary = phoneStore.diaryForDate(dateKey);
    expect(phoneDiary, isNotNull);
    expect(phoneDiary!.text, contains('성수동 카페에서 아이스 아메리카노'));

    final phoneChunks = await phoneBridge.listVoiceChunks();
    expect(phoneChunks.first['transcribedAtUtcMs'], isNotNull);
    expect(phoneChunks.first['syncState'], 'transcribed');
  });

  test('Priority 1 guard preserves raw audio when :42818 is offline & blocks pre-STT deletion; forceRevoke wipes', () async {
    final tempVaultDir = await Directory.systemTemp.createTemp(
      'tday_pc_offline_',
    );
    addTearDown(() async {
      if (await tempVaultDir.exists()) {
        await tempVaultDir.delete(recursive: true);
      }
    });

    final store = TdayStore();
    store.updateLlmConfig(const LlmConfig(endpointUrl: 'http://127.0.0.1:9'));
    final container = ProviderContainer(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(store),
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
      ],
    );
    addTearDown(container.dispose);
    final vault = PcAudioVault(
      secretStore: InMemorySecretStore(),
      directory: tempVaultDir,
    );
    // Unreachable port -> offline STT
    final offlineStt = WhisperSttService(baseUrl: 'http://127.0.0.1:1');
    final coordinator = VoiceLifelogCoordinator(
      store: store,
      vault: vault,
      stt: offlineStt,
      diaryGenerator: container.read(diaryGeneratorProvider),
    );

    final bytes = Uint8List.fromList([1, 2, 3, 4, 5]);
    final sha = VoiceDeletionPolicy.sha256Hex(bytes);
    final chunk = VoiceCaptureChunk(
      id: 'chunk_offline',
      sessionId: 's1',
      chunkSeq: 0,
      startedAtUtc: DateTime.utc(2026, 12, 24, 9),
      audioSha256: sha,
      sha256: sha,
      updatedAtUtc: DateTime.utc(2026, 12, 24, 9),
    );

    final processed = await coordinator.processIncomingChunk(
      chunk: chunk,
      rawAudioBytes: bytes,
    );
    expect(processed.syncState, VoiceSyncState.syncedToPc);
    expect(processed.transcribedAtUtc, isNull);

    // Priority 1 blocks retention purge and non-forced revoke
    final policy = VoiceDeletionPolicy(
      retention: AudioRetentionPolicy.deleteAfterStt,
    );
    expect(
      policy.canPurgeByRetention(processed, nowUtc: DateTime.utc(2026, 12, 31)),
      VoiceDeletionDecision.blockedUntranscribed,
    );
    expect(
      policy.evaluateRevoke(chunk: processed, epoch: 1, forceRevoke: false),
      VoiceDeletionDecision.blockedUntranscribed,
    );

    // Priority 3 forceRevoke: true allowed + chunkId:epoch idempotency
    expect(
      policy.evaluateRevoke(chunk: processed, epoch: 1, forceRevoke: true),
      VoiceDeletionDecision.forceRevokeAllowed,
    );
    expect(
      policy.evaluateRevoke(chunk: processed, epoch: 1, forceRevoke: true),
      VoiceDeletionDecision.alreadyProcessed,
    );

    // Phone bridge revokeVoiceChunks parity
    final bridge = SimulatedCollectorBridge();
    bridge.seedVoiceChunk({
      'chunkId': 'chunk_offline',
      'startedAtUtcMs': DateTime.utc(2026, 12, 24, 9).millisecondsSinceEpoch,
    }, bytes);
    final blocked = await bridge.revokeVoiceChunks(
      cutoffUtcMs: 0,
      epoch: 2,
      forceRevoke: false,
    );
    expect(blocked['chunk_offline'], 'GUARD_BLOCKED_UNTRANSCRIBED');
    final wiped = await bridge.revokeVoiceChunks(
      cutoffUtcMs: 0,
      epoch: 2,
      forceRevoke: true,
    );
    expect(wiped['chunk_offline'], 'FORCE_REVOKED_WIPED');
    expect(await bridge.readVoiceChunkBytes('chunk_offline'), isNull);
  });

  test('GoogleDriveAudioRelay deletes Drive audio_inbox/ ONLY after transcribedAtUtc != null && integrityVerified', () async {
    final target = _InMemoryDriveAudioRelayTarget();
    final relay = GoogleDriveAudioRelay(target: target);
    final raw = Uint8List.fromList(utf8.encode('drive-opus-payload'));
    await relay.pushEncryptedChunk(
      chunkId: 'chunk_drive_1',
      rawAudioBytes: raw,
      relayPassphrase: 'relay-secret-passphrase',
    );
    expect(target.files.containsKey('chunk_drive_1'), isTrue);

    // Case 1: Untranscribed -> Drive file must remain
    final deleted1 = await relay.pullAndProcess(
      relayPassphrase: 'relay-secret-passphrase',
      onChunkReady: (id, bytes, sha) async => (
        chunk: VoiceCaptureChunk(
          id: id,
          sessionId: 's',
          chunkSeq: 0,
          startedAtUtc: DateTime.utc(2026, 12, 24),
          audioSha256: sha,
          sha256: sha,
          syncState: VoiceSyncState.syncedToPc,
          updatedAtUtc: DateTime.utc(2026, 12, 24),
        ),
        integrityVerified: true,
      ),
    );
    expect(deleted1, 0);
    expect(target.files.containsKey('chunk_drive_1'), isTrue);

    // Case 2: Transcribed + verified -> Drive file deleted
    final deleted2 = await relay.pullAndProcess(
      relayPassphrase: 'relay-secret-passphrase',
      onChunkReady: (id, bytes, sha) async => (
        chunk: VoiceCaptureChunk(
          id: id,
          sessionId: 's',
          chunkSeq: 0,
          startedAtUtc: DateTime.utc(2026, 12, 24),
          audioSha256: sha,
          sha256: sha,
          syncState: VoiceSyncState.transcribed,
          transcribedAtUtc: DateTime.utc(2026, 12, 24, 1),
          updatedAtUtc: DateTime.utc(2026, 12, 24, 1),
        ),
        integrityVerified: true,
      ),
    );
    expect(deleted2, 1);
    expect(target.files.containsKey('chunk_drive_1'), isFalse);
  });

  test('DiaryGenerator preserves user-edited diary into pendingAiDraftText & builds chronological summary', () async {
    final store = TdayStore();
    store.updateLlmConfig(const LlmConfig(endpointUrl: 'http://127.0.0.1:9'));
    final container = ProviderContainer(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(store),
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
      ],
    );
    addTearDown(container.dispose);
    final day = DateTime(2026, 12, 24);
    final dateKey = DiaryGenerator.dateKeyOf(day);
    store.saveDailyDiary(
      DailyDiary(
        dateKey: dateKey,
        text: '내가 직접 쓴 소중한 일기',
        engine: 'manual',
        model: 'user',
        createdAtUtc: DateTime.utc(2026, 12, 24, 10),
        isUserEdited: true,
      ),
    );
    store.upsertVoiceTranscript(
      VoiceTranscriptSegment(
        id: 'seg_1',
        chunkId: 'c1',
        dateKey: dateKey,
        startedAtUtc: DateTime(2026, 12, 24, 15, 30).toUtc(),
        endedAtUtc: DateTime(2026, 12, 24, 15, 31).toUtc(),
        text: '저녁 장보기 메모',
        updatedAtUtc: DateTime.utc(2026, 12, 24, 15, 31),
      ),
    );

    final gen = container.read(diaryGeneratorProvider);
    final result = await gen.generateForDate(store: store, localDate: day);
    expect(result.text, '내가 직접 쓴 소중한 일기');
    expect(result.isUserEdited, isTrue);
    expect(result.pendingAiDraftText, contains('저녁 장보기 메모'));
    expect(result.sourceFingerprint, isNotNull);
  });

  test('ingestCollectedData syncs listVoiceChunks into store and preserves transcribedAtUtc', () async {
    final store = TdayStore(seed: false);
    final bridge = SimulatedCollectorBridge();
    final startedAt = DateTime.utc(2026, 12, 25, 8, 30);
    final rawOpus = Uint8List.fromList([1, 2, 3, 4]);
    final audioSha = VoiceDeletionPolicy.sha256Hex(rawOpus);

    bridge.seedVoiceChunk({
      'chunkId': 'watch_chunk_1',
      'sessionId': 'sess_1',
      'chunkSeq': 1,
      'captureMode': 'vad',
      'startedAtUtcMs': startedAt.millisecondsSinceEpoch,
      'durationMs': 15000,
      'byteSize': 128,
      'audioByteSize': rawOpus.length,
      'audioSha256': audioSha,
      'sha256': audioSha,
      'keyVersion': 1,
      'epoch': 1,
      'syncState': 'onPhone',
    }, rawOpus);

    await ingestCollectedData(store, bridge);
    expect(store.voiceChunks.length, 1);
    expect(store.voiceChunks.first.id, 'watch_chunk_1');
    expect(store.voiceChunks.first.syncState, VoiceSyncState.onPhone);

    final transcribedAt = DateTime.utc(2026, 12, 25, 9, 0);
    store.markVoiceChunkTranscribed('watch_chunk_1', transcribedAt);

    // Re-ingest when native bridge still reports onPhone -> store keeps transcribedAtUtc
    await ingestCollectedData(store, bridge);
    expect(store.voiceChunks.first.isTranscribed, isTrue);
    expect(store.voiceChunks.first.transcribedAtUtc, transcribedAt);
  });

  test(
    'SimulatedCollectorBridge toggles Phone low-power VAD capture state',
    () async {
      final bridge = SimulatedCollectorBridge();
      final initial = await bridge.getPhoneVoiceCaptureStatus();
      expect(initial['isRecording'], isFalse);

      final started = await bridge.togglePhoneVoiceCapture();
      expect(started['isRecording'], isTrue);

      final stopped = await bridge.togglePhoneVoiceCapture();
      expect(stopped['isRecording'], isFalse);
    },
  );
}
