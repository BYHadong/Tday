package com.byhadong.tday.wear.data

import android.content.Context
import com.byhadong.tday.wear.crypto.WatchCryptoManager
import com.byhadong.tday.wear.model.AudioRetentionPolicy
import com.byhadong.tday.wear.model.RevokeAuditState
import com.byhadong.tday.wear.model.VoiceCaptureMode
import com.byhadong.tday.wear.model.VoiceChunkRecord
import com.byhadong.tday.wear.model.VoiceSyncState
import com.byhadong.tday.wear.policy.DeletionOutcome
import com.byhadong.tday.wear.policy.DeletionPolicyEngine
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

data class RevokeSummary(
    val wipedCount: Int,
    val blockedCount: Int,
    val idempotentCount: Int,
    val affectedChunkIds: List<String>,
)

/**
 * Thread-safe local repository for encrypted 60-second .opus.enc chunks,
 * enforcing the 256 MB cap and Priority 1 > 2 > 3 deletion policy.
 */
class ChunkRepository private constructor(
    private val rootDir: File,
    private val cryptoManager: WatchCryptoManager = WatchCryptoManager(),
    private val policyEngine: DeletionPolicyEngine = DeletionPolicyEngine(),
) {
    private val lock = Any()
    private val indexFile = File(rootDir, "chunks_index.json")
    private val chunksDir = File(rootDir, "chunks").apply { mkdirs() }

    private val _chunksFlow = MutableStateFlow<List<VoiceChunkRecord>>(emptyList())
    val chunksFlow: StateFlow<List<VoiceChunkRecord>> = _chunksFlow.asStateFlow()

    init {
        loadFromDisk()
    }

    fun getChunkFile(chunkId: String): File = File(chunksDir, "$chunkId.opus.enc")

    fun getPendingBytes(): Long = synchronized(lock) {
        _chunksFlow.value
            .filter { !it.tombstoned && it.syncState != VoiceSyncState.AUDIO_PURGED && it.syncState != VoiceSyncState.REVOKED }
            .sumOf { it.byteSize }
    }

    fun canAcceptChunk(incomingBytes: Long = 0L): Boolean =
        DeletionPolicyEngine.canAcceptNewChunk(getPendingBytes(), incomingBytes)

    fun getPendingForUpload(nowUtcMs: Long = System.currentTimeMillis()): List<VoiceChunkRecord> = synchronized(lock) {
        _chunksFlow.value.filter {
            !it.tombstoned &&
                it.syncState != VoiceSyncState.AUDIO_PURGED &&
                it.syncState != VoiceSyncState.REVOKED &&
                (it.syncState == VoiceSyncState.WATCH_QUEUED ||
                    (it.syncState == VoiceSyncState.ON_PHONE &&
                        (it.ackLeaseExpiresAtUtcMs == null || nowUtcMs >= it.ackLeaseExpiresAtUtcMs)))
        }
    }

    fun getUnsentCount(nowUtcMs: Long = System.currentTimeMillis()): Int =
        getPendingForUpload(nowUtcMs).size

    fun getOnPhoneCount(nowUtcMs: Long = System.currentTimeMillis()): Int = synchronized(lock) {
        _chunksFlow.value.count {
            !it.tombstoned &&
                it.syncState == VoiceSyncState.ON_PHONE &&
                it.ackLeaseExpiresAtUtcMs != null &&
                nowUtcMs < it.ackLeaseExpiresAtUtcMs
        }
    }

    fun getTodayCount(nowUtcMs: Long = System.currentTimeMillis()): Int = synchronized(lock) {
        val zone = ZoneId.systemDefault()
        val today = LocalDate.now(zone)
        _chunksFlow.value.count { chunk ->
            !chunk.tombstoned &&
                Instant.ofEpochMilli(chunk.startedAtUtcMs).atZone(zone).toLocalDate() == today
        }
    }

    fun addEncryptedChunk(
        chunkId: String,
        sessionId: String,
        chunkSeq: Int,
        captureMode: VoiceCaptureMode,
        startedAtUtcMs: Long,
        durationMs: Long,
        rawAudioFile: File,
    ): VoiceChunkRecord? = synchronized(lock) {
        if (!canAcceptChunk(rawAudioFile.length())) {
            WatchCryptoManager.zeroWipeFile(rawAudioFile)
            return null
        }
        val encryptedFile = getChunkFile(chunkId)
        val sealedInfo = cryptoManager.sealFileWithMetadata(rawAudioFile, encryptedFile)
        val record = VoiceChunkRecord(
            chunkId = chunkId,
            sessionId = sessionId,
            chunkSeq = chunkSeq,
            captureMode = captureMode,
            startedAtUtcMs = startedAtUtcMs,
            durationMs = durationMs,
            byteSize = encryptedFile.length(),
            audioByteSize = sealedInfo.audioByteSize,
            sha256 = sealedInfo.envelopeSha256,
            audioSha256 = sealedInfo.audioSha256,
            keyVersion = cryptoManager.activeKeyVersion,
            syncState = VoiceSyncState.WATCH_QUEUED,
            epoch = 1L,
            filePath = encryptedFile.absolutePath,
        )
        upsertInternal(record)
        record
    }

    fun grantAckLease(
        chunkId: String,
        nowUtcMs: Long = System.currentTimeMillis(),
        leaseDurationMs: Long = 600_000L,
    ): VoiceChunkRecord? =
        synchronized(lock) {
            val current = _chunksFlow.value.firstOrNull { it.chunkId == chunkId } ?: return null
            val updated = policyEngine.applyAckLease(current, nowUtcMs, leaseDurationMs)
            upsertInternal(updated)
            updated
        }

    fun markVerifiedAckAndDelete(
        chunkId: String,
        nowUtcMs: Long = System.currentTimeMillis(),
    ): VoiceChunkRecord? = synchronized(lock) {
        val current = _chunksFlow.value.firstOrNull { it.chunkId == chunkId } ?: return null
        val decision = policyEngine.applyVerifiedAckDeletion(current, nowUtcMs)
        if (decision.shouldZeroWipeFile) {
            if (current.filePath.isNotEmpty()) {
                val pathFile = File(current.filePath)
                if (pathFile.exists()) {
                    WatchCryptoManager.zeroWipeFile(pathFile)
                }
            }
            val defaultFile = getChunkFile(chunkId)
            if (defaultFile.exists()) {
                WatchCryptoManager.zeroWipeFile(defaultFile)
            }
        }
        upsertInternal(decision.updatedChunk)
        decision.updatedChunk
    }

    fun markTranscribed(
        chunkId: String,
        transcribedAtUtcMs: Long,
        integrityVerified: Boolean,
    ): VoiceChunkRecord? = synchronized(lock) {
        val current = _chunksFlow.value.firstOrNull { it.chunkId == chunkId } ?: return null
        val updated = policyEngine.applyTranscriptionComplete(current, transcribedAtUtcMs, integrityVerified)
        upsertInternal(updated)
        updated
    }

    fun runRetentionCleanup(
        policy: AudioRetentionPolicy = AudioRetentionPolicy.KEEP_7_DAYS,
        nowUtcMs: Long = System.currentTimeMillis(),
    ): Int = synchronized(lock) {
        var purged = 0
        val updatedList = _chunksFlow.value.map { chunk ->
            val decision = policyEngine.evaluateRetentionPurge(chunk, policy, nowUtcMs)
            if (decision.shouldZeroWipeFile && chunk.filePath.isNotEmpty()) {
                WatchCryptoManager.zeroWipeFile(File(chunk.filePath))
                purged++
            }
            decision.updatedChunk
        }
        replaceAllInternal(updatedList)
        purged
    }

    fun revokeRecent(
        nowUtcMs: Long = System.currentTimeMillis(),
        forceRevoke: Boolean = false,
        requestEpoch: Long? = null,
    ): RevokeSummary = synchronized(lock) {
        val cutoff = nowUtcMs - DeletionPolicyEngine.RECENT_REVOKE_WINDOW_MS
        var wiped = 0
        var blocked = 0
        var idempotent = 0
        val affectedIds = mutableListOf<String>()

        val updatedList = _chunksFlow.value.map { chunk ->
            if (chunk.startedAtUtcMs < cutoff) {
                chunk
            } else {
                val epochToUse = requestEpoch ?: (chunk.epoch + 1L)
                val decision = policyEngine.evaluateRevoke(chunk, epochToUse, forceRevoke)
                when (decision.outcome) {
                    DeletionOutcome.FORCE_REVOKED_WIPED,
                    DeletionOutcome.REVOKED_WIPED -> {
                        if (decision.shouldZeroWipeFile && chunk.filePath.isNotEmpty()) {
                            WatchCryptoManager.zeroWipeFile(File(chunk.filePath))
                        }
                        wiped++
                        affectedIds.add(chunk.chunkId)
                    }
                    DeletionOutcome.GUARD_BLOCKED_UNTRANSCRIBED -> {
                        blocked++
                        affectedIds.add(chunk.chunkId)
                    }
                    DeletionOutcome.IDEMPOTENT_NOOP -> idempotent++
                    else -> Unit
                }
                decision.updatedChunk
            }
        }
        replaceAllInternal(updatedList)
        RevokeSummary(wiped, blocked, idempotent, affectedIds)
    }

    private fun upsertInternal(record: VoiceChunkRecord) {
        val current = _chunksFlow.value.toMutableList()
        val idx = current.indexOfFirst { it.chunkId == record.chunkId }
        if (idx >= 0) current[idx] = record else current.add(record)
        replaceAllInternal(current)
    }

    private fun replaceAllInternal(list: List<VoiceChunkRecord>) {
        _chunksFlow.value = list
        saveToDisk(list)
    }

    private fun loadFromDisk() {
        if (!indexFile.exists()) return
        try {
            val arr = JSONArray(indexFile.readText())
            val loaded = buildList {
                for (i in 0 until arr.length()) {
                    val obj = arr.getJSONObject(i)
                    add(
                        VoiceChunkRecord(
                            chunkId = obj.getString("chunkId"),
                            sessionId = obj.getString("sessionId"),
                            chunkSeq = obj.getInt("chunkSeq"),
                            captureMode = VoiceCaptureMode.fromWireName(obj.optString("captureMode")),
                            startedAtUtcMs = obj.getLong("startedAtUtcMs"),
                            durationMs = obj.getLong("durationMs"),
                            byteSize = obj.getLong("byteSize"),
                            audioByteSize = obj.optLong("audioByteSize", 0L),
                            sha256 = obj.getString("sha256"),
                            audioSha256 = obj.optString("audioSha256", ""),
                            keyVersion = obj.optInt("keyVersion", 1),
                            syncState = VoiceSyncState.fromWireName(obj.optString("syncState")),
                            epoch = obj.optLong("epoch", 1L),
                            ackLeaseExpiresAtUtcMs = if (obj.isNull("ackLeaseExpiresAtUtcMs")) null else obj.getLong("ackLeaseExpiresAtUtcMs"),
                            transcribedAtUtcMs = if (obj.isNull("transcribedAtUtcMs")) null else obj.getLong("transcribedAtUtcMs"),
                            integrityVerified = obj.optBoolean("integrityVerified", false),
                            revokeAuditState = RevokeAuditState.valueOf(obj.optString("revokeAuditState", RevokeAuditState.NONE.name)),
                            tombstoned = obj.optBoolean("tombstoned", false),
                            filePath = obj.optString("filePath", ""),
                        ),
                    )
                }
            }
            _chunksFlow.value = loaded
        } catch (_: Exception) {
            _chunksFlow.value = emptyList()
        }
    }

    private fun saveToDisk(list: List<VoiceChunkRecord>) {
        val arr = JSONArray()
        list.forEach { c ->
            arr.put(
                JSONObject().apply {
                    put("chunkId", c.chunkId)
                    put("sessionId", c.sessionId)
                    put("chunkSeq", c.chunkSeq)
                    put("captureMode", c.captureMode.wireName)
                    put("startedAtUtcMs", c.startedAtUtcMs)
                    put("durationMs", c.durationMs)
                    put("byteSize", c.byteSize)
                    put("audioByteSize", c.audioByteSize)
                    put("sha256", c.sha256)
                    put("audioSha256", c.audioSha256)
                    put("keyVersion", c.keyVersion)
                    put("syncState", c.syncState.wireName)
                    put("epoch", c.epoch)
                    put("ackLeaseExpiresAtUtcMs", c.ackLeaseExpiresAtUtcMs ?: JSONObject.NULL)
                    put("transcribedAtUtcMs", c.transcribedAtUtcMs ?: JSONObject.NULL)
                    put("integrityVerified", c.integrityVerified)
                    put("revokeAuditState", c.revokeAuditState.name)
                    put("tombstoned", c.tombstoned)
                    put("filePath", c.filePath)
                },
            )
        }
        indexFile.writeText(arr.toString())
    }

    companion object {
        @Volatile
        private var instance: ChunkRepository? = null

        fun getInstance(context: Context): ChunkRepository =
            instance ?: synchronized(this) {
                instance ?: ChunkRepository(File(context.filesDir, "tday_voice")).also {
                    instance = it
                }
            }
    }
}
