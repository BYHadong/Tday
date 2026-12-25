package com.byhadong.tday.wear

import com.byhadong.tday.wear.model.AudioRetentionPolicy
import com.byhadong.tday.wear.model.RevokeAuditState
import com.byhadong.tday.wear.model.VoiceCaptureMode
import com.byhadong.tday.wear.model.VoiceChunkRecord
import com.byhadong.tday.wear.model.VoiceSyncState
import com.byhadong.tday.wear.policy.DeletionOutcome
import com.byhadong.tday.wear.policy.DeletionPolicyEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DeletionPolicyEngineTest {

    private fun sampleChunk(
        chunkId: String = "sess1_1",
        syncState: VoiceSyncState = VoiceSyncState.WATCH_QUEUED,
        transcribedAtUtcMs: Long? = null,
        integrityVerified: Boolean = false,
        epoch: Long = 1L,
    ) = VoiceChunkRecord(
        chunkId = chunkId,
        sessionId = "sess1",
        chunkSeq = 1,
        captureMode = VoiceCaptureMode.ONE_TAP,
        startedAtUtcMs = 1_700_000_000_000L,
        durationMs = 60_000L,
        byteSize = 120_000L,
        sha256 = "abc123",
        keyVersion = 1,
        syncState = syncState,
        epoch = epoch,
        transcribedAtUtcMs = transcribedAtUtcMs,
        integrityVerified = integrityVerified,
    )

    @Test
    fun priority1BlocksRetentionPurgeUntilTranscribedAndVerified() {
        val engine = DeletionPolicyEngine()
        val untranscribed = sampleChunk()
        val d1 = engine.evaluateRetentionPurge(untranscribed, AudioRetentionPolicy.KEEP_7_DAYS, 1_800_000_000_000L)
        assertEquals(DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED, d1.outcome)
        assertFalse(d1.shouldZeroWipeFile)

        // ackLease grants temporary lease but does not bypass Priority 1
        val leased = engine.applyAckLease(untranscribed, nowUtcMs = 1_700_000_060_000L)
        assertEquals(VoiceSyncState.ON_PHONE, leased.syncState)
        assertNotNull(leased.ackLeaseExpiresAtUtcMs)
        val d2 = engine.evaluateRetentionPurge(leased, AudioRetentionPolicy.KEEP_7_DAYS, 1_800_000_000_000L)
        assertEquals(DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED, d2.outcome)
        assertFalse(d2.shouldZeroWipeFile)

        // Transcribed without integrityVerified still blocked
        val unverified = engine.applyTranscriptionComplete(leased, 1_700_000_120_000L, integrityVerified = false)
        val d3 = engine.evaluateRetentionPurge(unverified, AudioRetentionPolicy.KEEP_7_DAYS, 1_800_000_000_000L)
        assertEquals(DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED, d3.outcome)
    }

    @Test
    fun priority2AllowsPurgeAfterKeep7DaysFromTranscribedAt() {
        val engine = DeletionPolicyEngine()
        val transcribedAt = 1_700_000_120_000L
        val verified = engine.applyTranscriptionComplete(sampleChunk(), transcribedAt, integrityVerified = true)
        assertTrue(engine.isPriority1Satisfied(verified))

        // Before 7 days -> not expired
        val sixDaysLater = transcribedAt + (6L * 24L * 60L * 60L * 1000L)
        val early = engine.evaluateRetentionPurge(verified, AudioRetentionPolicy.KEEP_7_DAYS, sixDaysLater)
        assertEquals(DeletionOutcome.RETENTION_NOT_EXPIRED, early.outcome)
        assertFalse(early.shouldZeroWipeFile)

        // After 7 days -> purged
        val eightDaysLater = transcribedAt + (8L * 24L * 60L * 60L * 1000L)
        val expired = engine.evaluateRetentionPurge(verified, AudioRetentionPolicy.KEEP_7_DAYS, eightDaysLater)
        assertEquals(DeletionOutcome.RETENTION_EXPIRED_PURGE, expired.outcome)
        assertTrue(expired.shouldZeroWipeFile)
        assertTrue(expired.updatedChunk.tombstoned)
        assertEquals(VoiceSyncState.AUDIO_PURGED, expired.updatedChunk.syncState)
    }

    @Test
    fun priority3NormalRevokeBlockedWhenUntranscribedAndForceRevokeWipesWithAudit() {
        val engine = DeletionPolicyEngine()
        val untranscribed = sampleChunk(chunkId = "c_guard", epoch = 1L)

        // Normal revoke blocked by Priority 1
        val blocked = engine.evaluateRevoke(untranscribed, requestEpoch = 2L, forceRevoke = false)
        assertEquals(DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED, blocked.outcome)
        assertFalse(blocked.shouldZeroWipeFile)
        assertFalse(blocked.updatedChunk.tombstoned)
        assertEquals(RevokeAuditState.GUARD_BLOCKED_UNTRANSCRIBED, blocked.updatedChunk.revokeAuditState)

        // Explicit forceRevoke = true on new epoch performs zero-wipe + tombstone + audit
        val forced = engine.evaluateRevoke(blocked.updatedChunk, requestEpoch = 3L, forceRevoke = true)
        assertEquals(DeletionOutcome.FORCE_REVOKED_WIPED, forced.outcome)
        assertTrue(forced.shouldZeroWipeFile)
        assertTrue(forced.updatedChunk.tombstoned)
        assertEquals(VoiceSyncState.REVOKED, forced.updatedChunk.syncState)
        assertEquals(RevokeAuditState.FORCE_REVOKED_WIPED, forced.updatedChunk.revokeAuditState)

        // Duplicate chunkId:epoch is idempotent NOOP
        val dup = engine.evaluateRevoke(forced.updatedChunk, requestEpoch = 3L, forceRevoke = true)
        assertEquals(DeletionOutcome.IDEMPOTENT_NOOP, dup.outcome)
        assertFalse(dup.shouldZeroWipeFile)
    }

    @Test
    fun storageCap256MbAndBattery25PercentGuards() {
        val cap = DeletionPolicyEngine.MAX_PENDING_QUEUE_BYTES
        assertEquals(256L * 1024L * 1024L, cap)
        assertTrue(DeletionPolicyEngine.canAcceptNewChunk(cap - 1024L, 1024L))
        assertFalse(DeletionPolicyEngine.canAcceptNewChunk(cap, 1L))

        assertTrue(DeletionPolicyEngine.shouldStopForBattery(25))
        assertTrue(DeletionPolicyEngine.shouldStopForBattery(10))
        assertFalse(DeletionPolicyEngine.shouldStopForBattery(26))
    }

    @Test
    fun verifiedAckDeletesImmediatelyAndTombstonesIdempotently() {
        val engine = DeletionPolicyEngine()
        val chunk = sampleChunk(
            chunkId = "c_verified_ack",
            syncState = VoiceSyncState.WATCH_QUEUED,
        )
        val now = 1_700_000_060_000L

        val decision = engine.applyVerifiedAckDeletion(chunk, nowUtcMs = now)
        assertEquals(DeletionOutcome.RETENTION_EXPIRED_PURGE, decision.outcome)
        assertTrue(decision.shouldZeroWipeFile)
        assertTrue(decision.updatedChunk.tombstoned)
        assertTrue(decision.updatedChunk.integrityVerified)
        assertEquals(VoiceSyncState.AUDIO_PURGED, decision.updatedChunk.syncState)
        assertEquals(null, decision.updatedChunk.ackLeaseExpiresAtUtcMs)
        assertEquals(now, decision.updatedChunk.transcribedAtUtcMs)

        // Repeated ACK is an idempotent no-op.
        val dup = engine.applyVerifiedAckDeletion(decision.updatedChunk, nowUtcMs = now + 1000L)
        assertEquals(DeletionOutcome.IDEMPOTENT_NOOP, dup.outcome)
        assertFalse(dup.shouldZeroWipeFile)
    }
}
