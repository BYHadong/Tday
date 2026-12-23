package com.byhadong.tday.wear.sync

import android.content.Context
import com.byhadong.tday.wear.data.ChunkRepository
import com.byhadong.tday.wear.model.VoiceChunkRecord
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.tasks.await
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer

/**
 * Wearable Data Layer client for streaming encrypted 60-second .opus.enc chunks
 * via ChannelClient (/voice/chunk) and sending /voice/revoke_recent commands.
 */
class WatchDataLayerSync(
    private val context: Context,
    private val repository: ChunkRepository = ChunkRepository.getInstance(context),
) {
    private val capabilityClient by lazy { Wearable.getCapabilityClient(context) }
    private val channelClient by lazy { Wearable.getChannelClient(context) }
    private val messageClient by lazy { Wearable.getMessageClient(context) }
    private val nodeClient by lazy { Wearable.getNodeClient(context) }

    suspend fun syncPendingChunks(): Int {
        val nodeId = resolvePhoneNodeId() ?: return 0
        val pending = repository.getPendingForUpload()
        var sent = 0
        for (chunk in pending) {
            val file = File(chunk.filePath)
            if (!file.exists()) continue
            if (streamChunk(nodeId, chunk, file)) {
                sent++
            }
        }
        return sent
    }

    suspend fun sendRevokeRecent(
        cutoffUtcMs: Long,
        epoch: Long,
        forceRevoke: Boolean,
        chunkIds: List<String>,
    ): Boolean {
        val nodeId = resolvePhoneNodeId() ?: return false
        val payload = JSONObject().apply {
            put("cutoffUtc", cutoffUtcMs)
            put("epoch", epoch)
            put("forceRevoke", forceRevoke)
            put("chunkIds", chunkIds.joinToString(","))
        }.toString().toByteArray(Charsets.UTF_8)
        return try {
            messageClient.sendMessage(nodeId, PATH_REVOKE_RECENT, payload).await()
            true
        } catch (_: Exception) {
            false
        }
    }

    private suspend fun streamChunk(
        nodeId: String,
        chunk: VoiceChunkRecord,
        encryptedFile: File,
    ): Boolean {
        return try {
            val channel = channelClient.openChannel(nodeId, PATH_CHUNK).await()
            val headerJson = JSONObject().apply {
                put("chunkId", chunk.chunkId)
                put("sessionId", chunk.sessionId)
                put("chunkSeq", chunk.chunkSeq)
                put("captureMode", chunk.captureMode.wireName)
                put("startedAtUtcMs", chunk.startedAtUtcMs)
                put("durationMs", chunk.durationMs)
                put("byteSize", chunk.byteSize)
                put("sha256", chunk.sha256)
                put("keyVersion", chunk.keyVersion)
                put("epoch", chunk.epoch)
            }.toString().toByteArray(Charsets.UTF_8)

            val outputStream = channelClient.getOutputStream(channel).await()
            outputStream.use { out ->
                val lenPrefix = ByteBuffer.allocate(4).putInt(headerJson.size).array()
                out.write(lenPrefix)
                out.write(headerJson)
                encryptedFile.inputStream().use { input ->
                    input.copyTo(out)
                }
                out.flush()
            }
            channelClient.close(channel).await()
            true
        } catch (_: Exception) {
            false
        }
    }

    private suspend fun resolvePhoneNodeId(): String? {
        return try {
            val capInfo = capabilityClient
                .getCapability(PHONE_CAPABILITY, CapabilityClient.FILTER_REACHABLE)
                .await()
            val capableNode = capInfo.nodes.firstOrNull { it.isNearby } ?: capInfo.nodes.firstOrNull()
            if (capableNode != null) return capableNode.id

            val connected = nodeClient.connectedNodes.await()
            connected.firstOrNull { it.isNearby }?.id ?: connected.firstOrNull()?.id
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        const val PHONE_CAPABILITY = "tday_phone_collector"
        const val PATH_CHUNK = "/voice/chunk"
        const val PATH_ACK = "/voice/ack"
        const val PATH_TRANSCRIBED = "/voice/transcribed"
        const val PATH_REVOKE_RECENT = "/voice/revoke_recent"
    }
}
