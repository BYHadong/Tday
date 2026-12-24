package com.byhadong.tday

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Encrypted at-rest vault for Watch/Phone Ogg/Opus voice chunks on Android.
 *
 * Uses AndroidKeyStore (`AES/GCM/NoPadding`, 256-bit) and enforces Priority 1
 * (`transcribedAt` guard) > Priority 2 (`keep7Days`) > Priority 3 (`chunkId:epoch` revoke).
 */
class PhoneAudioVault(private val context: Context) {
    private val vaultDir = File(context.filesDir, "audio_vault").apply { mkdirs() }
    private val indexFile = File(vaultDir, "index.json")
    private val lock = Any()

    data class ChunkRecord(
        val chunkId: String,
        val sessionId: String,
        val chunkSeq: Int,
        val captureMode: String,
        val startedAtUtcMs: Long,
        val durationMs: Long,
        val byteSize: Int,
        val audioByteSize: Int,
        val audioSha256: String,
        val sha256: String,
        val keyVersion: Int,
        val epoch: Long,
        val transcribedAtUtcMs: Long?,
        val syncState: String,
        val isRevoked: Boolean,
        val updatedAtUtcMs: Long,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "chunkId" to chunkId,
            "sessionId" to sessionId,
            "chunkSeq" to chunkSeq,
            "captureMode" to captureMode,
            "startedAtUtcMs" to startedAtUtcMs,
            "durationMs" to durationMs,
            "byteSize" to byteSize,
            "audioByteSize" to audioByteSize,
            "audioSha256" to audioSha256,
            "sha256" to sha256,
            "keyVersion" to keyVersion,
            "epoch" to epoch,
            "transcribedAtUtcMs" to transcribedAtUtcMs,
            "syncState" to syncState,
            "isRevoked" to isRevoked,
            "updatedAtUtcMs" to updatedAtUtcMs,
        )

        fun toJson(): JSONObject = JSONObject().apply {
            put("chunkId", chunkId)
            put("sessionId", sessionId)
            put("chunkSeq", chunkSeq)
            put("captureMode", captureMode)
            put("startedAtUtcMs", startedAtUtcMs)
            put("durationMs", durationMs)
            put("byteSize", byteSize)
            put("audioByteSize", audioByteSize)
            put("audioSha256", audioSha256)
            put("sha256", sha256)
            put("keyVersion", keyVersion)
            put("epoch", epoch)
            if (transcribedAtUtcMs != null) put("transcribedAtUtcMs", transcribedAtUtcMs)
            put("syncState", syncState)
            put("isRevoked", isRevoked)
            put("updatedAtUtcMs", updatedAtUtcMs)
        }

        companion object {
            fun fromJson(obj: JSONObject): ChunkRecord = ChunkRecord(
                chunkId = obj.optString("chunkId"),
                sessionId = obj.optString("sessionId"),
                chunkSeq = obj.optInt("chunkSeq", 0),
                captureMode = obj.optString("captureMode", "vad"),
                startedAtUtcMs = obj.optLong("startedAtUtcMs", 0L),
                durationMs = obj.optLong("durationMs", 0L),
                byteSize = obj.optInt("byteSize", 0),
                audioByteSize = obj.optInt("audioByteSize", 0),
                audioSha256 = obj.optString("audioSha256"),
                sha256 = obj.optString("sha256"),
                keyVersion = obj.optInt("keyVersion", 1),
                epoch = obj.optLong("epoch", 0L),
                transcribedAtUtcMs = if (obj.has("transcribedAtUtcMs") && !obj.isNull("transcribedAtUtcMs")) {
                    obj.optLong("transcribedAtUtcMs")
                } else {
                    null
                },
                syncState = obj.optString("syncState", "onPhone"),
                isRevoked = obj.optBoolean("isRevoked", false),
                updatedAtUtcMs = obj.optLong("updatedAtUtcMs", System.currentTimeMillis()),
            )
        }
    }

    sealed class RevokeOutcome {
        data object ForceRevokedWiped : RevokeOutcome()
        data object GuardBlockedUntranscribed : RevokeOutcome()
        data object AlreadyProcessed : RevokeOutcome()
        data object NotFound : RevokeOutcome()
    }

    fun sealChunk(header: JSONObject, rawAudioBytes: ByteArray): ChunkRecord {
        val chunkId = header.optString("chunkId")
        require(chunkId.isNotBlank()) { "chunkId is required" }
        val expectedAudioSha = header.optString("audioSha256")
        val actualAudioSha = sha256Hex(rawAudioBytes)
        if (expectedAudioSha.isNotBlank() && !expectedAudioSha.equals(actualAudioSha, ignoreCase = true)) {
            throw IllegalArgumentException("audioSha256 mismatch")
        }

        val encrypted = encryptBytes(rawAudioBytes)
        val outFile = chunkFile(chunkId)
        val tmpFile = File(vaultDir, "$chunkId.opus.enc.tmp")
        tmpFile.writeBytes(encrypted)
        if (!tmpFile.renameTo(outFile)) {
            outFile.writeBytes(encrypted)
            tmpFile.delete()
        }

        val record = ChunkRecord(
            chunkId = chunkId,
            sessionId = header.optString("sessionId"),
            chunkSeq = header.optInt("chunkSeq", 0),
            captureMode = header.optString("captureMode", "vad"),
            startedAtUtcMs = header.optLong("startedAtUtcMs", System.currentTimeMillis()),
            durationMs = header.optLong("durationMs", 0L),
            byteSize = header.optInt("byteSize", rawAudioBytes.size),
            audioByteSize = rawAudioBytes.size,
            audioSha256 = actualAudioSha,
            sha256 = header.optString("sha256", actualAudioSha),
            keyVersion = header.optInt("keyVersion", 1),
            epoch = header.optLong("epoch", 0L),
            transcribedAtUtcMs = null,
            syncState = "onPhone",
            isRevoked = false,
            updatedAtUtcMs = System.currentTimeMillis(),
        )

        synchronized(lock) {
            val state = loadIndexLocked()
            state.chunks[chunkId] = record
            saveIndexLocked(state)
        }
        onChunkSealedListener?.invoke(chunkId)
        return record
    }

    fun unsealChunkBytes(chunkId: String): ByteArray? {
        val file = chunkFile(chunkId)
        if (!file.exists()) return null
        val encrypted = file.readBytes()
        return decryptBytes(encrypted)
    }

    fun listChunks(): List<ChunkRecord> = synchronized(lock) {
        loadIndexLocked().chunks.values.sortedBy { it.startedAtUtcMs }
    }

    fun markTranscribed(chunkId: String, transcribedAtUtcMs: Long): ChunkRecord? {
        val updated = synchronized(lock) {
            val state = loadIndexLocked()
            val existing = state.chunks[chunkId] ?: return null
            val next = existing.copy(
                transcribedAtUtcMs = existing.transcribedAtUtcMs ?: transcribedAtUtcMs,
                syncState = if (existing.isRevoked) "revoked" else "transcribed",
                updatedAtUtcMs = System.currentTimeMillis(),
            )
            state.chunks[chunkId] = next
            cleanupExpiredLocked(state, System.currentTimeMillis())
            saveIndexLocked(state)
            next
        }
        return updated
    }

    fun revokeRecent(
        cutoffUtcMs: Long,
        epoch: Long,
        forceRevoke: Boolean,
        chunkIds: List<String> = emptyList(),
    ): Map<String, RevokeOutcome> = synchronized(lock) {
        val state = loadIndexLocked()
        val results = mutableMapOf<String, RevokeOutcome>()
        val targets = if (chunkIds.isNotEmpty()) {
            chunkIds
        } else {
            state.chunks.values.filter { it.startedAtUtcMs >= cutoffUtcMs }.map { it.chunkId }
        }

        for (id in targets) {
            val idempotencyKey = "$id:$epoch"
            if (state.processedRevokes.contains(idempotencyKey)) {
                results[id] = RevokeOutcome.AlreadyProcessed
                continue
            }
            val existing = state.chunks[id]
            if (existing == null) {
                results[id] = RevokeOutcome.NotFound
                continue
            }
            // Priority 1: Guard against deleting untranscribed audio unless user forceRevoke == true
            if (existing.transcribedAtUtcMs == null && !forceRevoke) {
                results[id] = RevokeOutcome.GuardBlockedUntranscribed
                continue
            }
            zeroWipeFile(chunkFile(id))
            state.chunks[id] = existing.copy(
                syncState = "revoked",
                isRevoked = true,
                updatedAtUtcMs = System.currentTimeMillis(),
            )
            state.processedRevokes.add(idempotencyKey)
            results[id] = RevokeOutcome.ForceRevokedWiped
        }
        saveIndexLocked(state)
        results
    }

    private fun cleanupExpiredLocked(state: VaultIndex, nowMs: Long) {
        for ((id, rec) in state.chunks.entries.toList()) {
            val transcribedAt = rec.transcribedAtUtcMs ?: continue // Priority 1 guard
            if (rec.syncState == "audioPurged" || rec.isRevoked) continue
            if (nowMs - transcribedAt >= KEEP_7_DAYS_MS) {
                zeroWipeFile(chunkFile(id))
                state.chunks[id] = rec.copy(
                    syncState = "audioPurged",
                    updatedAtUtcMs = nowMs,
                )
            }
        }
    }

    private fun chunkFile(chunkId: String): File {
        val safeId = chunkId.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        return File(vaultDir, "$safeId.opus.enc")
    }

    private fun zeroWipeFile(file: File) {
        if (!file.exists()) return
        try {
            val len = file.length()
            if (len > 0) {
                RandomAccessFile(file, "rw").use { raf ->
                    raf.seek(0)
                    val zeros = ByteArray(minOf(len.toInt(), 4096))
                    var remaining = len
                    while (remaining > 0) {
                        val toWrite = minOf(remaining, zeros.size.toLong()).toInt()
                        raf.write(zeros, 0, toWrite)
                        remaining -= toWrite
                    }
                    raf.fd.sync()
                }
            }
        } catch (_: Exception) {
        } finally {
            file.delete()
        }
    }

    private fun getOrCreateMasterKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    private fun encryptBytes(plaintext: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateMasterKey())
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plaintext)
        return ByteArray(1 + iv.size + ciphertext.size).apply {
            this[0] = iv.size.toByte()
            System.arraycopy(iv, 0, this, 1, iv.size)
            System.arraycopy(ciphertext, 0, this, 1 + iv.size, ciphertext.size)
        }
    }

    private fun decryptBytes(blob: ByteArray): ByteArray {
        require(blob.size > 13) { "Encrypted blob too short" }
        val ivLen = blob[0].toInt() and 0xFF
        require(blob.size > 1 + ivLen) { "Invalid IV length" }
        val iv = blob.copyOfRange(1, 1 + ivLen)
        val ciphertext = blob.copyOfRange(1 + ivLen, blob.size)
        val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateMasterKey(), GCMParameterSpec(128, iv))
        return cipher.doFinal(ciphertext)
    }

    private data class VaultIndex(
        val chunks: MutableMap<String, ChunkRecord>,
        val processedRevokes: MutableSet<String>,
    )

    private fun loadIndexLocked(): VaultIndex {
        if (!indexFile.exists()) {
            return VaultIndex(mutableMapOf(), mutableSetOf())
        }
        return try {
            val root = JSONObject(indexFile.readText())
            val chunksArr = root.optJSONArray("chunks") ?: JSONArray()
            val chunks = mutableMapOf<String, ChunkRecord>()
            for (i in 0 until chunksArr.length()) {
                val rec = ChunkRecord.fromJson(chunksArr.getJSONObject(i))
                if (rec.chunkId.isNotEmpty()) chunks[rec.chunkId] = rec
            }
            val revokesArr = root.optJSONArray("processedRevokes") ?: JSONArray()
            val revokes = mutableSetOf<String>()
            for (i in 0 until revokesArr.length()) {
                revokes.add(revokesArr.getString(i))
            }
            VaultIndex(chunks, revokes)
        } catch (_: Exception) {
            VaultIndex(mutableMapOf(), mutableSetOf())
        }
    }

    private fun saveIndexLocked(state: VaultIndex) {
        val root = JSONObject().apply {
            val chunksArr = JSONArray()
            state.chunks.values.forEach { chunksArr.put(it.toJson()) }
            put("chunks", chunksArr)
            val revokesArr = JSONArray()
            state.processedRevokes.forEach { revokesArr.put(it) }
            put("processedRevokes", revokesArr)
        }
        val tmp = File(vaultDir, "index.json.tmp")
        tmp.writeText(root.toString())
        if (!tmp.renameTo(indexFile)) {
            indexFile.writeText(root.toString())
            tmp.delete()
        }
    }

    companion object {
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "tday_phone_audio_master_v1"
        private const val AES_GCM_TRANSFORMATION = "AES/GCM/NoPadding"
        private const val KEEP_7_DAYS_MS = 7L * 24L * 60L * 60L * 1000L

        @Volatile
        var onChunkSealedListener: ((String) -> Unit)? = null

        fun sha256Hex(bytes: ByteArray): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
            return digest.joinToString("") { "%02x".format(it) }
        }
    }
}
