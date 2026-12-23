import 'dart:convert';

import 'package:crypto/crypto.dart';

/// How a watch/phone voice capture session was triggered.
enum VoiceCaptureMode {
  oneTap,
  session,
  vad;

  static VoiceCaptureMode parse(String? raw) {
    return switch (raw) {
      'oneTap' => VoiceCaptureMode.oneTap,
      'session' => VoiceCaptureMode.session,
      'vad' => VoiceCaptureMode.vad,
      _ => VoiceCaptureMode.vad,
    };
  }
}

/// Lifecycle state of an encrypted 60-second Ogg/Opus voice chunk.
enum VoiceSyncState {
  watchQueued,
  onPhone,
  uploadedDriveInbox,
  syncedToPc,
  transcribed,
  audioPurged,
  revoked;

  static VoiceSyncState parse(String? raw) {
    return switch (raw) {
      'watchQueued' => VoiceSyncState.watchQueued,
      'onPhone' => VoiceSyncState.onPhone,
      'uploadedDriveInbox' => VoiceSyncState.uploadedDriveInbox,
      'syncedToPc' => VoiceSyncState.syncedToPc,
      'transcribed' => VoiceSyncState.transcribed,
      'audioPurged' => VoiceSyncState.audioPurged,
      'revoked' => VoiceSyncState.revoked,
      _ => VoiceSyncState.onPhone,
    };
  }
}

/// Retention policy for raw `.opus.enc` audio after STT transcription.
enum AudioRetentionPolicy {
  deleteAfterStt,
  keep7Days,
  keep30Days,
  keepForever;

  static AudioRetentionPolicy parse(String? raw) {
    return switch (raw) {
      'deleteAfterStt' => AudioRetentionPolicy.deleteAfterStt,
      'keep7Days' => AudioRetentionPolicy.keep7Days,
      'keep30Days' => AudioRetentionPolicy.keep30Days,
      'keepForever' => AudioRetentionPolicy.keepForever,
      _ => AudioRetentionPolicy.keep7Days,
    };
  }
}

/// Metadata for a 60-second rolling encrypted Ogg/Opus voice chunk.
class VoiceCaptureChunk {
  const VoiceCaptureChunk({
    required this.id,
    required this.sessionId,
    required this.chunkSeq,
    this.sourceDevice = 'watch',
    this.captureMode = VoiceCaptureMode.vad,
    required this.startedAtUtc,
    this.durationMs = 0,
    this.codec = 'opus',
    this.byteSize = 0,
    this.audioByteSize = 0,
    required this.audioSha256,
    required this.sha256,
    this.keyVersion = 1,
    this.epoch = 0,
    this.syncState = VoiceSyncState.onPhone,
    this.transcribedAtUtc,
    this.expiresAtUtc,
    this.isDeleted = false,
    required this.updatedAtUtc,
  });

  final String id;
  final String sessionId;
  final int chunkSeq;
  final String sourceDevice;
  final VoiceCaptureMode captureMode;
  final DateTime startedAtUtc;
  final int durationMs;
  final String codec;
  final int byteSize;
  final int audioByteSize;
  final String audioSha256;
  final String sha256;
  final int keyVersion;
  final int epoch;
  final VoiceSyncState syncState;
  final DateTime? transcribedAtUtc;
  final DateTime? expiresAtUtc;
  final bool isDeleted;
  final DateTime updatedAtUtc;

  bool get isTranscribed =>
      transcribedAtUtc != null && syncState == VoiceSyncState.transcribed;

  VoiceCaptureChunk copyWith({
    String? id,
    String? sessionId,
    int? chunkSeq,
    String? sourceDevice,
    VoiceCaptureMode? captureMode,
    DateTime? startedAtUtc,
    int? durationMs,
    String? codec,
    int? byteSize,
    int? audioByteSize,
    String? audioSha256,
    String? sha256,
    int? keyVersion,
    int? epoch,
    VoiceSyncState? syncState,
    DateTime? transcribedAtUtc,
    DateTime? expiresAtUtc,
    bool? isDeleted,
    DateTime? updatedAtUtc,
  }) {
    return VoiceCaptureChunk(
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      chunkSeq: chunkSeq ?? this.chunkSeq,
      sourceDevice: sourceDevice ?? this.sourceDevice,
      captureMode: captureMode ?? this.captureMode,
      startedAtUtc: startedAtUtc ?? this.startedAtUtc,
      durationMs: durationMs ?? this.durationMs,
      codec: codec ?? this.codec,
      byteSize: byteSize ?? this.byteSize,
      audioByteSize: audioByteSize ?? this.audioByteSize,
      audioSha256: audioSha256 ?? this.audioSha256,
      sha256: sha256 ?? this.sha256,
      keyVersion: keyVersion ?? this.keyVersion,
      epoch: epoch ?? this.epoch,
      syncState: syncState ?? this.syncState,
      transcribedAtUtc: transcribedAtUtc ?? this.transcribedAtUtc,
      expiresAtUtc: expiresAtUtc ?? this.expiresAtUtc,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'sessionId': sessionId,
    'chunkSeq': chunkSeq,
    'sourceDevice': sourceDevice,
    'captureMode': captureMode.name,
    'startedAtUtc': startedAtUtc.toUtc().toIso8601String(),
    'durationMs': durationMs,
    'codec': codec,
    'byteSize': byteSize,
    'audioByteSize': audioByteSize,
    'audioSha256': audioSha256,
    'sha256': sha256,
    'keyVersion': keyVersion,
    'epoch': epoch,
    'syncState': syncState.name,
    if (transcribedAtUtc != null)
      'transcribedAtUtc': transcribedAtUtc!.toUtc().toIso8601String(),
    if (expiresAtUtc != null)
      'expiresAtUtc': expiresAtUtc!.toUtc().toIso8601String(),
    'isDeleted': isDeleted,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
  };

  factory VoiceCaptureChunk.fromJson(Map<String, Object?> json) {
    final startedMs = json['startedAtUtcMs'];
    final transcribedMs = json['transcribedAtUtcMs'];
    final updatedMs = json['updatedAtUtcMs'];
    return VoiceCaptureChunk(
      id: (json['id'] ?? json['chunkId']) as String? ?? '',
      sessionId: json['sessionId'] as String? ?? '',
      chunkSeq: (json['chunkSeq'] as num?)?.toInt() ?? 0,
      sourceDevice: json['sourceDevice'] as String? ?? 'watch',
      captureMode: VoiceCaptureMode.parse(json['captureMode'] as String?),
      startedAtUtc: startedMs is num
          ? DateTime.fromMillisecondsSinceEpoch(startedMs.toInt(), isUtc: true)
          : (DateTime.tryParse(json['startedAtUtc'] as String? ?? '')
                    ?.toUtc() ??
                DateTime.now().toUtc()),
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      codec: json['codec'] as String? ?? 'opus',
      byteSize: (json['byteSize'] as num?)?.toInt() ?? 0,
      audioByteSize: (json['audioByteSize'] as num?)?.toInt() ?? 0,
      audioSha256: json['audioSha256'] as String? ?? '',
      sha256: json['sha256'] as String? ?? '',
      keyVersion: (json['keyVersion'] as num?)?.toInt() ?? 1,
      epoch: (json['epoch'] as num?)?.toInt() ?? 0,
      syncState: VoiceSyncState.parse(json['syncState'] as String?),
      transcribedAtUtc: transcribedMs is num
          ? DateTime.fromMillisecondsSinceEpoch(
              transcribedMs.toInt(),
              isUtc: true,
            )
          : DateTime.tryParse(json['transcribedAtUtc'] as String? ?? '')
                ?.toUtc(),
      expiresAtUtc: DateTime.tryParse(json['expiresAtUtc'] as String? ?? '')
          ?.toUtc(),
      isDeleted:
          (json['isDeleted'] as bool? ?? false) ||
          (json['isRevoked'] as bool? ?? false),
      updatedAtUtc: updatedMs is num
          ? DateTime.fromMillisecondsSinceEpoch(updatedMs.toInt(), isUtc: true)
          : (DateTime.tryParse(json['updatedAtUtc'] as String? ?? '')
                    ?.toUtc() ??
                DateTime.now().toUtc()),
    );
  }
}

/// Transcribed segment produced by PC local `whisper-server` (`:42818`).
class VoiceTranscriptSegment {
  const VoiceTranscriptSegment({
    required this.id,
    required this.chunkId,
    required this.dateKey,
    required this.startedAtUtc,
    required this.endedAtUtc,
    this.startOffsetMs = 0,
    this.endOffsetMs = 0,
    required this.text,
    this.avgLogProb = 0.0,
    this.noSpeechProb = 0.0,
    this.locationVisitId,
    this.activityBlockId,
    this.linkedPaymentId,
    this.isRedacted = false,
    this.isDeleted = false,
    required this.updatedAtUtc,
  });

  final String id;
  final String chunkId;
  final String dateKey;
  final DateTime startedAtUtc;
  final DateTime endedAtUtc;
  final int startOffsetMs;
  final int endOffsetMs;
  final String text;
  final double avgLogProb;
  final double noSpeechProb;
  final String? locationVisitId;
  final String? activityBlockId;
  final String? linkedPaymentId;
  final bool isRedacted;
  final bool isDeleted;
  final DateTime updatedAtUtc;

  Map<String, Object?> toJson() => {
    'id': id,
    'chunkId': chunkId,
    'dateKey': dateKey,
    'startedAtUtc': startedAtUtc.toUtc().toIso8601String(),
    'endedAtUtc': endedAtUtc.toUtc().toIso8601String(),
    'startOffsetMs': startOffsetMs,
    'endOffsetMs': endOffsetMs,
    'text': text,
    'avgLogProb': avgLogProb,
    'noSpeechProb': noSpeechProb,
    if (locationVisitId != null) 'locationVisitId': locationVisitId,
    if (activityBlockId != null) 'activityBlockId': activityBlockId,
    if (linkedPaymentId != null) 'linkedPaymentId': linkedPaymentId,
    'isRedacted': isRedacted,
    'isDeleted': isDeleted,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
  };

  factory VoiceTranscriptSegment.fromJson(Map<String, Object?> json) =>
      VoiceTranscriptSegment(
        id: json['id'] as String? ?? '',
        chunkId: json['chunkId'] as String? ?? '',
        dateKey: json['dateKey'] as String? ?? '',
        startedAtUtc:
            DateTime.tryParse(json['startedAtUtc'] as String? ?? '')?.toUtc() ??
            DateTime.now().toUtc(),
        endedAtUtc:
            DateTime.tryParse(json['endedAtUtc'] as String? ?? '')?.toUtc() ??
            DateTime.now().toUtc(),
        startOffsetMs: (json['startOffsetMs'] as num?)?.toInt() ?? 0,
        endOffsetMs: (json['endOffsetMs'] as num?)?.toInt() ?? 0,
        text: json['text'] as String? ?? '',
        avgLogProb: (json['avgLogProb'] as num?)?.toDouble() ?? 0.0,
        noSpeechProb: (json['noSpeechProb'] as num?)?.toDouble() ?? 0.0,
        locationVisitId: json['locationVisitId'] as String?,
        activityBlockId: json['activityBlockId'] as String?,
        linkedPaymentId: json['linkedPaymentId'] as String?,
        isRedacted: json['isRedacted'] as bool? ?? false,
        isDeleted: json['isDeleted'] as bool? ?? false,
        updatedAtUtc:
            DateTime.tryParse(json['updatedAtUtc'] as String? ?? '')?.toUtc() ??
            DateTime.now().toUtc(),
      );
}

/// Result of evaluating Priority 1 > 2 > 3 deletion on a [VoiceCaptureChunk].
enum VoiceDeletionDecision {
  /// Priority 1 blocked deletion because `transcribedAtUtc == null` (and not forceRevoke).
  blockedUntranscribed,

  /// Priority 2 retention expiry allowed purging raw audio.
  purgeRetentionExpired,

  /// Priority 3 user-initiated `forceRevoke: true` allowed immediate zero-wipe.
  forceRevokeAllowed,

  /// Already processed for this `chunkId:epoch` idempotency key.
  alreadyProcessed,
}

/// Pure Priority 1 > Priority 2 > Priority 3 deletion policy & idempotency guard.
class VoiceDeletionPolicy {
  VoiceDeletionPolicy({this.retention = AudioRetentionPolicy.keep7Days});

  final AudioRetentionPolicy retention;
  final Set<String> _processedRevokes = <String>{};

  static Duration retentionDuration(AudioRetentionPolicy policy) {
    return switch (policy) {
      AudioRetentionPolicy.deleteAfterStt => Duration.zero,
      AudioRetentionPolicy.keep7Days => const Duration(days: 7),
      AudioRetentionPolicy.keep30Days => const Duration(days: 30),
      AudioRetentionPolicy.keepForever => const Duration(days: 36500),
    };
  }

  /// Evaluates whether [chunk] may be purged by automatic retention cleanup (Priority 1 > 2).
  VoiceDeletionDecision canPurgeByRetention(
    VoiceCaptureChunk chunk, {
    required DateTime nowUtc,
    bool integrityVerified = true,
  }) {
    // Priority 1: Never auto-delete untranscribed or unverified audio.
    if (chunk.transcribedAtUtc == null || !integrityVerified) {
      return VoiceDeletionDecision.blockedUntranscribed;
    }
    if (retention == AudioRetentionPolicy.keepForever) {
      return VoiceDeletionDecision.blockedUntranscribed;
    }
    final age = nowUtc.toUtc().difference(chunk.transcribedAtUtc!.toUtc());
    if (age >= retentionDuration(retention)) {
      return VoiceDeletionDecision.purgeRetentionExpired;
    }
    return VoiceDeletionDecision.blockedUntranscribed;
  }

  /// Evaluates Priority 3 `/voice/revoke_recent` with `chunkId:epoch` idempotency.
  VoiceDeletionDecision evaluateRevoke({
    required VoiceCaptureChunk chunk,
    required int epoch,
    required bool forceRevoke,
  }) {
    final key = '${chunk.id}:$epoch';
    if (_processedRevokes.contains(key)) {
      return VoiceDeletionDecision.alreadyProcessed;
    }
    if (chunk.transcribedAtUtc == null && !forceRevoke) {
      return VoiceDeletionDecision.blockedUntranscribed;
    }
    _processedRevokes.add(key);
    return VoiceDeletionDecision.forceRevokeAllowed;
  }

  /// Computes hex SHA-256 of raw bytes.
  static String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

  /// Computes deterministic fingerprint for [dateKey] diary inputs.
  static String diaryFingerprint({
    required String dateKey,
    required List<String> chunkIds,
    required List<String> segmentIds,
  }) {
    final sorted = [...chunkIds, ...segmentIds]..sort();
    return sha256
        .convert(utf8.encode('$dateKey|${sorted.join(",")}'))
        .toString()
        .substring(0, 16);
  }
}
