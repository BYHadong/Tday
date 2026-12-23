package com.byhadong.tday.wear.sync

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.util.Log
import com.byhadong.tday.wear.crypto.WatchCryptoManager
import com.byhadong.tday.wear.data.ChunkRepository
import com.byhadong.tday.wear.model.VoiceChunkRecord
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.CapabilityInfo
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.tasks.await
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer

/**
 * Wearable Data Layer client for streaming raw Ogg/Opus bytes (unsealed in memory only
 * from AndroidKeyStore .opus.enc) via ChannelClient (/voice/chunk), plus
 * ConnectivityManager + CapabilityClient auto-flush when Phone or Wi-Fi recovers.
 */
class WatchDataLayerSync(
    private val context: Context,
    private val repository: ChunkRepository = ChunkRepository.getInstance(context),
    private val cryptoManager: WatchCryptoManager = WatchCryptoManager(),
) {
    private val capabilityClient by lazy { Wearable.getCapabilityClient(context) }
    private val channelClient by lazy { Wearable.getChannelClient(context) }
    private val messageClient by lazy { Wearable.getMessageClient(context) }
    private val nodeClient by lazy { Wearable.getNodeClient(context) }

    suspend fun isPhoneReachable(): Boolean = resolvePhoneNodeId() != null

    suspend fun syncPendingChunks(): Int = syncMutex.withLock {
        val pending = repository.getPendingForUpload()
        if (pending.isEmpty()) return 0

        val nodeId = resolvePhoneNodeId()
        if (nodeId == null) {
            _phoneReachableFlow.value = false
            Log.i(TAG, "Phone node unreachable; retaining ${pending.size} encrypted chunks in WATCH_QUEUED")
            return 0
        }
        _phoneReachableFlow.value = true

        var sent = 0
        for (chunk in pending) {
            val file = File(chunk.filePath)
            if (!file.exists()) continue
            if (streamChunk(nodeId, chunk, file)) {
                sent++
            }
        }
        if (sent > 0) {
            Log.i(TAG, "Streamed $sent/${pending.size} chunks to phone node")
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

    /**
     * Unseals encrypted .opus.enc in memory ONLY (zero plaintext on disk) and streams:
     * [4B big-endian headerLen][UTF-8 headerJson][raw Ogg/Opus bytes].
     */
    private suspend fun streamChunk(
        nodeId: String,
        chunk: VoiceChunkRecord,
        encryptedFile: File,
    ): Boolean {
        var rawAudioBytes: ByteArray? = null
        return try {
            val envelopeBytes = encryptedFile.readBytes()
            rawAudioBytes = cryptoManager.unsealBytes(envelopeBytes)
            val audioByteSize = rawAudioBytes.size.toLong()
            val audioSha256 = if (chunk.audioSha256.isNotEmpty()) {
                chunk.audioSha256
            } else {
                WatchCryptoManager.sha256Hex(rawAudioBytes)
            }

            val channel = channelClient.openChannel(nodeId, PATH_CHUNK).await()
            val headerJson = JSONObject().apply {
                put("chunkId", chunk.chunkId)
                put("sessionId", chunk.sessionId)
                put("chunkSeq", chunk.chunkSeq)
                put("captureMode", chunk.captureMode.wireName)
                put("startedAtUtcMs", chunk.startedAtUtcMs)
                put("durationMs", chunk.durationMs)
                put("byteSize", chunk.byteSize)
                put("audioByteSize", audioByteSize)
                put("audioSha256", audioSha256)
                put("sha256", chunk.sha256)
                put("keyVersion", chunk.keyVersion)
                put("epoch", chunk.epoch)
            }.toString().toByteArray(Charsets.UTF_8)

            val outputStream = channelClient.getOutputStream(channel).await()
            outputStream.use { out ->
                val lenPrefix = ByteBuffer.allocate(4).putInt(headerJson.size).array()
                out.write(lenPrefix)
                out.write(headerJson)
                out.write(rawAudioBytes)
                out.flush()
            }
            channelClient.close(channel).await()
            true
        } catch (e: Exception) {
            Log.w(TAG, "streamChunk failed for ${chunk.chunkId}: ${e.javaClass.simpleName}")
            false
        } finally {
            rawAudioBytes?.fill(0)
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
        private const val TAG = "WatchDataLayerSync"
        const val PHONE_CAPABILITY = "tday_phone_collector"
        const val PATH_CHUNK = "/voice/chunk"
        const val PATH_ACK = "/voice/ack"
        const val PATH_TRANSCRIBED = "/voice/transcribed"
        const val PATH_REVOKE_RECENT = "/voice/revoke_recent"

        private val syncMutex = Mutex()
        private val coordinatorScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        @Volatile
        private var listenersRegistered = false

        private val _phoneReachableFlow = MutableStateFlow(false)
        val phoneReachableFlow: StateFlow<Boolean> = _phoneReachableFlow.asStateFlow()

        /**
         * Registers ConnectivityManager.NetworkCallback (Wi-Fi/network available) and
         * CapabilityClient.OnCapabilityChangedListener (tday_phone_collector) once so
         * queued chunks auto-flush when phone or Wi-Fi connectivity recovers.
         */
        fun ensureConnectivityAutoFlush(context: Context) {
            if (listenersRegistered) return
            synchronized(this) {
                if (listenersRegistered) return
                listenersRegistered = true
                val appCtx = context.applicationContext
                val sync = WatchDataLayerSync(appCtx)

                try {
                    val cm = appCtx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                    val request = NetworkRequest.Builder()
                        .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                        .build()
                    cm?.registerNetworkCallback(
                        request,
                        object : ConnectivityManager.NetworkCallback() {
                            override fun onAvailable(network: Network) {
                                coordinatorScope.launch { sync.syncPendingChunks() }
                            }
                        },
                    )
                } catch (e: Exception) {
                    Log.w(TAG, "NetworkCallback registration skipped: ${e.javaClass.simpleName}")
                }

                try {
                    val capClient = Wearable.getCapabilityClient(appCtx)
                    capClient.addListener(
                        CapabilityClient.OnCapabilityChangedListener { info: CapabilityInfo ->
                            val reachable = info.nodes.isNotEmpty()
                            _phoneReachableFlow.value = reachable
                            if (reachable) {
                                coordinatorScope.launch { sync.syncPendingChunks() }
                            }
                        },
                        PHONE_CAPABILITY,
                    )
                } catch (e: Exception) {
                    Log.w(TAG, "Capability listener registration skipped: ${e.javaClass.simpleName}")
                }
            }
        }
    }
}
