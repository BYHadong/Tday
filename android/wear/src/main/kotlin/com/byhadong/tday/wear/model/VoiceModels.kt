package com.byhadong.tday.wear.model

/**
 * Matches Dart VoiceCaptureMode enum in WATCH_VOICE_LIFELOG_PLAN.md.
 */
enum class VoiceCaptureMode(val wireName: String, val labelKo: String) {
    VAD("vad", "VAD"),
    ONE_TAP("oneTap", "원탭"),
    SESSION("session", "세션"),
    ;

    companion object {
        fun fromWireName(value: String?): VoiceCaptureMode =
            entries.firstOrNull { it.wireName == value } ?: VAD
    }
}

/**
 * Matches Dart VoiceSyncState enum in WATCH_VOICE_LIFELOG_PLAN.md.
 */
enum class VoiceSyncState(val wireName: String) {
    WATCH_QUEUED("watchQueued"),
    ON_PHONE("onPhone"),
    UPLOADED_DRIVE_INBOX("uploadedDriveInbox"),
    SYNCED_TO_PC("syncedToPc"),
    TRANSCRIBED("transcribed"),
    AUDIO_PURGED("audioPurged"),
    REVOKED("revoked"),
    ;

    companion object {
        fun fromWireName(value: String?): VoiceSyncState =
            entries.firstOrNull { it.wireName == value } ?: WATCH_QUEUED
    }
}

/**
 * Matches Dart AudioRetentionPolicy enum in WATCH_VOICE_LIFELOG_PLAN.md.
 */
enum class AudioRetentionPolicy(val retentionMs: Long?) {
    DELETE_AFTER_STT(0L),
    KEEP_7_DAYS(7L * 24L * 60L * 60L * 1000L),
    KEEP_30_DAYS(30L * 24L * 60L * 60L * 1000L),
    KEEP_FOREVER(null),
}

/**
 * Audit state recorded when /voice/revoke_recent conflicts with Priority 1 guard
 * or is explicitly force-revoked by the user.
 */
enum class RevokeAuditState {
    NONE,
    GUARD_BLOCKED_UNTRANSCRIBED,
    FORCE_REVOKED_WIPED,
}

enum class ComplicationStatus(val shortLabel: String) {
    IDLE("IDLE"),
    REC("REC"),
    MUTE("MUTE"),
}

enum class VadPowerProfile(
    val wireName: String,
    val labelKo: String,
    val silenceSleepMs: Long,
    val deepEcoSleepMs: Long,
    val tailHangoverMs: Long,
) {
    ECO("eco", "초절전", silenceSleepMs = 1_500L, deepEcoSleepMs = 3_500L, tailHangoverMs = 4_000L),
    BALANCED("balanced", "표준", silenceSleepMs = 500L, deepEcoSleepMs = 1_500L, tailHangoverMs = 5_000L),
    ;

    companion object {
        fun fromWireName(value: String?): VadPowerProfile =
            entries.firstOrNull { it.wireName == value } ?: ECO
    }
}

data class VoiceChunkRecord(
    val chunkId: String,
    val sessionId: String,
    val chunkSeq: Int,
    val captureMode: VoiceCaptureMode,
    val startedAtUtcMs: Long,
    val durationMs: Long,
    val byteSize: Long,
    val audioByteSize: Long = 0L,
    val sha256: String,
    val audioSha256: String = "",
    val keyVersion: Int,
    val syncState: VoiceSyncState = VoiceSyncState.WATCH_QUEUED,
    val epoch: Long = 1L,
    val ackLeaseExpiresAtUtcMs: Long? = null,
    val transcribedAtUtcMs: Long? = null,
    val integrityVerified: Boolean = false,
    val revokeAuditState: RevokeAuditState = RevokeAuditState.NONE,
    val tombstoned: Boolean = false,
    val filePath: String = "",
)

data class SyncProgress(
    val isSyncing: Boolean = false,
    val sentCount: Int = 0,
    val totalCount: Int = 0,
    val currentChunkId: String? = null,
) {
    val remainingCount: Int
        get() = (totalCount - sentCount).coerceAtLeast(0)

    val fraction: Float
        get() = if (totalCount <= 0) 0f else (sentCount.toFloat() / totalCount.toFloat()).coerceIn(0f, 1f)
}

data class RecorderSnapshot(
    val isRecording: Boolean = false,
    val isMuted: Boolean = false,
    val mode: VoiceCaptureMode = VoiceCaptureMode.VAD,
    val vadProfile: VadPowerProfile = VadPowerProfile.ECO,
    val elapsedMs: Long = 0L,
    val amplitudeLevel: Float = 0f,
    val isSpeechActive: Boolean = false,
    val isSentinelStandby: Boolean = false,
    val isOffBodyPaused: Boolean = false,
    val skippedSilentCount: Int = 0,
    val todayCount: Int = 0,
    val pendingCount: Int = 0,
    val unsentCount: Int = 0,
    val onPhoneCount: Int = 0,
    val pendingBytes: Long = 0L,
    val ackLeaseCount: Int = 0,
    val transcribedCount: Int = 0,
    val batteryPercent: Int = 100,
    val phoneReachable: Boolean = false,
    val isSyncing: Boolean = false,
    val syncSentCount: Int = 0,
    val syncTotalCount: Int = 0,
    val syncRemainingCount: Int = 0,
    val currentSyncChunkId: String? = null,
    val lastStatusMessage: String? = null,
) {
    val syncProgressFraction: Float
        get() = if (syncTotalCount <= 0) 0f else (syncSentCount.toFloat() / syncTotalCount.toFloat()).coerceIn(0f, 1f)

    val complicationStatus: ComplicationStatus
        get() = when {
            !isRecording -> ComplicationStatus.IDLE
            isMuted -> ComplicationStatus.MUTE
            else -> ComplicationStatus.REC
        }
}
