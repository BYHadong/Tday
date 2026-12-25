package com.byhadong.tday.wear.policy

import com.byhadong.tday.wear.model.AudioRetentionPolicy
import com.byhadong.tday.wear.model.RevokeAuditState
import com.byhadong.tday.wear.model.VoiceChunkRecord
import com.byhadong.tday.wear.model.VoiceSyncState

enum class DeletionOutcome {
    /** Priority 1 satisfied and retention expired: safe to purge. */
    RETENTION_EXPIRED_PURGE,

    /** Priority 1 blocked automatic deletion or non-forced revoke. */
    GUARD_BLOCKED_UNTRANSCRIBED,

    /** Priority 2: retention window has not elapsed yet. */
    RETENTION_NOT_EXPIRED,

    /** Priority 3: explicit user forceRevoke = true performed zero-wipe + tombstone. */
    FORCE_REVOKED_WIPED,

    /** Priority 3: transcribed & verified chunk revoked cleanly. */
    REVOKED_WIPED,

    /** Duplicate chunkId:epoch request ignored idempotently. */
    IDEMPOTENT_NOOP,
}

data class PolicyDecision(
    val outcome: DeletionOutcome,
    val shouldZeroWipeFile: Boolean,
    val updatedChunk: VoiceChunkRecord,
)

/**
 * Enforces Override Rule 3 deletion priority (Priority 1 > Priority 2 > Priority 3)
 * and idempotency via chunkId:epoch + ackLease state transitions.
 */
class DeletionPolicyEngine {

    private val processedIdempotencyKeys = mutableSetOf<String>()

    fun idempotencyKey(chunkId: String, epoch: Long): String = "$chunkId:$epoch"

    /**
     * Priority 1 check: both transcription completion (transcribedAtUtcMs != null)
     * AND SHA-256 integrity verification (integrityVerified == true) are required.
     */
    fun isPriority1Satisfied(chunk: VoiceChunkRecord): Boolean =
        chunk.transcribedAtUtcMs != null &&
            chunk.syncState == VoiceSyncState.TRANSCRIBED &&
            chunk.integrityVerified

    /**
     * Phone transfer grants a temporary ackLease rather than immediate local destruction
     * when the ACK does not yet confirm SHA-256 verification.
     */
    fun applyAckLease(
        chunk: VoiceChunkRecord,
        nowUtcMs: Long,
        leaseDurationMs: Long = DEFAULT_ACK_LEASE_MS,
    ): VoiceChunkRecord {
        if (chunk.tombstoned || isPriority1Satisfied(chunk)) return chunk
        return chunk.copy(
            syncState = VoiceSyncState.ON_PHONE,
            ackLeaseExpiresAtUtcMs = nowUtcMs + leaseDurationMs,
        )
    }

    /**
     * Immediate post-ACK deletion once the phone confirms SHA-256 integrity verification
     * (integrityVerified == true) on /voice/ack. Tombstones the record so it can never
     * re-enter getPendingForUpload() and eliminates the 10-minute lease re-upload loop.
     */
    fun applyVerifiedAckDeletion(
        chunk: VoiceChunkRecord,
        nowUtcMs: Long,
    ): PolicyDecision {
        if (chunk.tombstoned || chunk.syncState == VoiceSyncState.AUDIO_PURGED) {
            return PolicyDecision(
                outcome = DeletionOutcome.IDEMPOTENT_NOOP,
                shouldZeroWipeFile = false,
                updatedChunk = chunk,
            )
        }
        val purged = chunk.copy(
            syncState = VoiceSyncState.AUDIO_PURGED,
            transcribedAtUtcMs = chunk.transcribedAtUtcMs ?: nowUtcMs,
            integrityVerified = true,
            ackLeaseExpiresAtUtcMs = null,
            tombstoned = true,
        )
        return PolicyDecision(
            outcome = DeletionOutcome.RETENTION_EXPIRED_PURGE,
            shouldZeroWipeFile = true,
            updatedChunk = purged,
        )
    }

    /**
     * Marks transcription + SHA-256 verification complete, unlocking Priority 2 retention cleanup.
     */
    fun applyTranscriptionComplete(
        chunk: VoiceChunkRecord,
        transcribedAtUtcMs: Long,
        integrityVerified: Boolean,
    ): VoiceChunkRecord {
        if (chunk.tombstoned) return chunk
        return chunk.copy(
            syncState = if (integrityVerified) VoiceSyncState.TRANSCRIBED else chunk.syncState,
            transcribedAtUtcMs = transcribedAtUtcMs,
            integrityVerified = integrityVerified,
        )
    }

    /**
     * Priority 2: Automatic cleanup after retention expiry (keep7Days default from transcribedAt).
     */
    fun evaluateRetentionPurge(
        chunk: VoiceChunkRecord,
        policy: AudioRetentionPolicy,
        nowUtcMs: Long,
    ): PolicyDecision {
        if (chunk.tombstoned || chunk.syncState == VoiceSyncState.AUDIO_PURGED) {
            return PolicyDecision(
                outcome = DeletionOutcome.IDEMPOTENT_NOOP,
                shouldZeroWipeFile = false,
                updatedChunk = chunk,
            )
        }
        if (!isPriority1Satisfied(chunk)) {
            return PolicyDecision(
                outcome = DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED,
                shouldZeroWipeFile = false,
                updatedChunk = chunk,
            )
        }
        val retentionMs = policy.retentionMs ?: return PolicyDecision(
            outcome = DeletionOutcome.RETENTION_NOT_EXPIRED,
            shouldZeroWipeFile = false,
            updatedChunk = chunk,
        )
        val transcribedAt = chunk.transcribedAtUtcMs ?: return PolicyDecision(
            outcome = DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED,
            shouldZeroWipeFile = false,
            updatedChunk = chunk,
        )
        if (nowUtcMs - transcribedAt < retentionMs) {
            return PolicyDecision(
                outcome = DeletionOutcome.RETENTION_NOT_EXPIRED,
                shouldZeroWipeFile = false,
                updatedChunk = chunk,
            )
        }
        val purged = chunk.copy(
            syncState = VoiceSyncState.AUDIO_PURGED,
            tombstoned = true,
        )
        return PolicyDecision(
            outcome = DeletionOutcome.RETENTION_EXPIRED_PURGE,
            shouldZeroWipeFile = true,
            updatedChunk = purged,
        )
    }

    /**
     * Priority 3: Recent 5-minute cascade revoke (/voice/revoke_recent) with chunkId:epoch idempotency.
     * - Normal revoke (forceRevoke = false) on untranscribed chunk -> GUARD_BLOCKED_UNTRANSCRIBED.
     * - Explicit user immediate destruction (forceRevoke = true) -> zero-wipe + tombstone + audit state.
     */
    fun evaluateRevoke(
        chunk: VoiceChunkRecord,
        requestEpoch: Long,
        forceRevoke: Boolean,
    ): PolicyDecision {
        val key = idempotencyKey(chunk.chunkId, requestEpoch)
        if (!processedIdempotencyKeys.add(key) || (chunk.tombstoned && requestEpoch <= chunk.epoch)) {
            return PolicyDecision(
                outcome = DeletionOutcome.IDEMPOTENT_NOOP,
                shouldZeroWipeFile = false,
                updatedChunk = chunk,
            )
        }

        if (!isPriority1Satisfied(chunk)) {
            return if (forceRevoke) {
                val updated = chunk.copy(
                    epoch = maxOf(chunk.epoch, requestEpoch),
                    syncState = VoiceSyncState.REVOKED,
                    revokeAuditState = RevokeAuditState.FORCE_REVOKED_WIPED,
                    tombstoned = true,
                )
                PolicyDecision(
                    outcome = DeletionOutcome.FORCE_REVOKED_WIPED,
                    shouldZeroWipeFile = true,
                    updatedChunk = updated,
                )
            } else {
                val blocked = chunk.copy(
                    epoch = maxOf(chunk.epoch, requestEpoch),
                    revokeAuditState = RevokeAuditState.GUARD_BLOCKED_UNTRANSCRIBED,
                )
                PolicyDecision(
                    outcome = DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED,
                    shouldZeroWipeFile = false,
                    updatedChunk = blocked,
                )
            }
        }

        val revoked = chunk.copy(
            epoch = maxOf(chunk.epoch, requestEpoch),
            syncState = VoiceSyncState.REVOKED,
            tombstoned = true,
        )
        return PolicyDecision(
            outcome = DeletionOutcome.REVOKED_WIPED,
            shouldZeroWipeFile = true,
            updatedChunk = revoked,
        )
    }

    companion object {
        const val MAX_PENDING_QUEUE_BYTES: Long = 256L * 1024L * 1024L
        const val BATTERY_CUTOFF_PERCENT: Int = 25
        const val RECENT_REVOKE_WINDOW_MS: Long = 5L * 60L * 1000L
        const val DEFAULT_ACK_LEASE_MS: Long = 15L * 60L * 1000L

        fun canAcceptNewChunk(currentPendingBytes: Long, incomingBytes: Long = 0L): Boolean =
            currentPendingBytes + incomingBytes <= MAX_PENDING_QUEUE_BYTES

        fun shouldStopForBattery(batteryPercent: Int): Boolean =
            batteryPercent in 0..BATTERY_CUTOFF_PERCENT
    }
}
