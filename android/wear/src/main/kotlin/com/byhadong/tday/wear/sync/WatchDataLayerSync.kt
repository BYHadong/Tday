package com.byhadong.tday.wear.sync

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.util.Log
import com.byhadong.tday.wear.crypto.WatchCryptoManager
import com.byhadong.tday.wear.data.ChunkRepository
import com.byhadong.tday.wear.model.SyncProgress
import com.byhadong.tday.wear.model.VoiceChunkRecord
import com.google.android.gms.wearable.Asset
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.CapabilityInfo
import com.google.android.gms.wearable.DataClient
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.CompletableDeferred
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
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap

data class SyncReport(
    val attempted: Int,
    val ackedCount: Int,
    val spooledCount: Int,
    val messageKo: String,
)

/**
 * Wearable Data Layer client for streaming raw Ogg/Opus bytes (unsealed in memory only
 * from AndroidKeyStore .opus.enc) via ChannelClient (/voice/chunk) with a DataClient +
 * Asset fallback (/voice/chunk_asset/<chunkId>) and ConnectivityManager + CapabilityClient
 * auto-flush when Phone or Wi-Fi recovers.
 */
class WatchDataLayerSync(
    private val context: Context,
    private val repository: ChunkRepository = ChunkRepository.getInstance(context),
    private val cryptoManager: WatchCryptoManager = WatchCryptoManager(),
) {
    private val capabilityClient by lazy { Wearable.getCapabilityClient(context) }
    private val channelClient by lazy { Wearable.getChannelClient(context) }
    private val dataClient by lazy { Wearable.getDataClient(context) }
    private val messageClient by lazy { Wearable.getMessageClient(context) }
    private val nodeClient by lazy { Wearable.getNodeClient(context) }

    suspend fun isPhoneReachable(): Boolean = resolvePhoneNodeId() != null

    suspend fun syncPendingChunks(): Int = syncPendingChunksWithReport().let { it.ackedCount + it.spooledCount }

    suspend fun syncPendingChunksWithReport(
        onProgress: ((SyncProgress) -> Unit)? = null,
    ): SyncReport = syncMutex.withLock {
        val pending = repository.getPendingForUpload()
        if (pending.isEmpty()) {
            onProgress?.invoke(SyncProgress(isSyncing = false, sentCount = 0, totalCount = 0, currentChunkId = null))
            repository.runRetentionCleanup()
            return SyncReport(0, 0, 0, "보낼 녹음 세션이 없습니다")
        }

        val total = pending.size
        onProgress?.invoke(
            SyncProgress(
                isSyncing = true,
                sentCount = 0,
                totalCount = total,
                currentChunkId = pending.firstOrNull()?.chunkId,
            ),
        )

        val connectedNodes = try {
            nodeClient.connectedNodes.await()
        } catch (_: Exception) {
            emptyList()
        }
        val capNodes = try {
            capabilityClient.getCapability(PHONE_CAPABILITY, CapabilityClient.FILTER_ALL).await().nodes
        } catch (_: Exception) {
            emptySet()
        }

        if (connectedNodes.isEmpty()) {
            _phoneReachableFlow.value = false
            Log.i(TAG, "Phone node unreachable; retaining $total encrypted chunks in WATCH_QUEUED")
            onProgress?.invoke(SyncProgress(isSyncing = false, sentCount = 0, totalCount = total, currentChunkId = null))
            return SyncReport(total, 0, 0, "폰 블루투스/Wi-Fi 미연결 (큐 보관)")
        }
        _phoneReachableFlow.value = true

        val nodeId = resolvePhoneNodeId() ?: connectedNodes.firstOrNull { it.isNearby }?.id ?: connectedNodes.first().id
        var acked = 0
        var spooled = 0

        for (chunk in pending) {
            val file = File(chunk.filePath)
            if (!file.exists()) {
                continue
            }
            onProgress?.invoke(
                SyncProgress(
                    isSyncing = true,
                    sentCount = acked + spooled,
                    totalCount = total,
                    currentChunkId = chunk.chunkId,
                ),
            )
            when (streamOrSpoolChunk(nodeId, chunk, file)) {
                TransferOutcome.ACKED -> acked++
                TransferOutcome.SPOOLED -> spooled++
                TransferOutcome.FAILED -> Unit
            }
            onProgress?.invoke(
                SyncProgress(
                    isSyncing = true,
                    sentCount = acked + spooled,
                    totalCount = total,
                    currentChunkId = chunk.chunkId,
                ),
            )
        }

        onProgress?.invoke(
            SyncProgress(
                isSyncing = false,
                sentCount = acked + spooled,
                totalCount = total,
                currentChunkId = null,
            ),
        )

        repository.runRetentionCleanup()

        val msg = when {
            acked > 0 && spooled == 0 -> "폰 전송 완료 (${acked}건 확인됨)"
            acked > 0 && spooled > 0 -> "전송 ${acked}건 확인 · ${spooled}건 백그라운드 대기"
            capNodes.isEmpty() -> "폰 Tday 앱 v0.2.4 업데이트 필요 (${spooled}건 대기)"
            spooled > 0 -> "폰 백그라운드 전송 등록 (${spooled}건)"
            else -> "폰 전송 실패 — 폰 Tday 앱을 열어주세요"
        }
        Log.i(TAG, "Sync report: attempted=$total acked=$acked spooled=$spooled")
        SyncReport(total, acked, spooled, msg)
    }

    suspend fun broadcastVadState(
        state: String,
        batteryPct: Int,
        timestampUtc: Long = System.currentTimeMillis(),
    ): Int {
        val payload = buildVadStatePayload(state, batteryPct, timestampUtc)
        val targets = linkedSetOf<String>()
        try {
            capabilityClient
                .getCapability(PHONE_CAPABILITY, CapabilityClient.FILTER_REACHABLE)
                .await()
                .nodes
                .forEach { targets.add(it.id) }
        } catch (_: Exception) {
        }
        if (targets.isEmpty()) {
            try {
                nodeClient.connectedNodes.await().forEach { targets.add(it.id) }
            } catch (_: Exception) {
            }
        }
        var sent = 0
        for (nodeId in targets) {
            try {
                messageClient.sendMessage(nodeId, PATH_VAD_STATE, payload).await()
                sent++
            } catch (e: Exception) {
                Log.w(TAG, "Failed to send $PATH_VAD_STATE to $nodeId: ${e.javaClass.simpleName}")
            }
        }
        Log.i(TAG, "Broadcast $PATH_VAD_STATE state=$state battery=$batteryPct targets=${targets.size} sent=$sent")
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

    private enum class TransferOutcome { ACKED, SPOOLED, FAILED }

    /**
     * Unseals encrypted .opus.enc in memory ONLY (zero plaintext on disk) and streams:
     * [4B big-endian headerLen][UTF-8 headerJson][raw Ogg/Opus bytes].
     * Does NOT close ChannelClient immediately after outputStream flush so the phone's
     * background executor can finish reading and send /voice/ack. Falls back to
     * DataClient + Asset if ChannelClient fails or ACK times out.
     */
    private suspend fun streamOrSpoolChunk(
        nodeId: String,
        chunk: VoiceChunkRecord,
        encryptedFile: File,
    ): TransferOutcome {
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

            val ackDeferred = CompletableDeferred<Boolean>()
            pendingAckWaiters[chunk.chunkId] = ackDeferred

            var channelAcked = false
            try {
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
                channelAcked = withTimeoutOrNull(ACK_WAIT_TIMEOUT_MS) {
                    ackDeferred.await()
                } == true
            } catch (e: Exception) {
                Log.w(TAG, "ChannelClient stream failed for ${chunk.chunkId}: ${e.javaClass.simpleName}")
            } finally {
                pendingAckWaiters.remove(chunk.chunkId)
            }

            if (channelAcked) {
                return TransferOutcome.ACKED
            }

            val spooled = spoolChunkViaDataClient(chunk, rawAudioBytes, audioByteSize, audioSha256)
            if (spooled) TransferOutcome.SPOOLED else TransferOutcome.FAILED
        } catch (e: Exception) {
            Log.w(TAG, "streamOrSpoolChunk failed for ${chunk.chunkId}: ${e.javaClass.simpleName}")
            TransferOutcome.FAILED
        } finally {
            rawAudioBytes?.fill(0)
        }
    }

    private suspend fun spoolChunkViaDataClient(
        chunk: VoiceChunkRecord,
        rawAudioBytes: ByteArray,
        audioByteSize: Long,
        audioSha256: String,
    ): Boolean {
        return try {
            val req = PutDataMapRequest.create("$PATH_CHUNK_ASSET_PREFIX${chunk.chunkId}").apply {
                dataMap.putString("chunkId", chunk.chunkId)
                dataMap.putString("sessionId", chunk.sessionId)
                dataMap.putInt("chunkSeq", chunk.chunkSeq)
                dataMap.putString("captureMode", chunk.captureMode.wireName)
                dataMap.putLong("startedAtUtcMs", chunk.startedAtUtcMs)
                dataMap.putLong("durationMs", chunk.durationMs)
                dataMap.putLong("byteSize", chunk.byteSize)
                dataMap.putLong("audioByteSize", audioByteSize)
                dataMap.putString("audioSha256", audioSha256)
                dataMap.putString("sha256", chunk.sha256)
                dataMap.putInt("keyVersion", chunk.keyVersion)
                dataMap.putLong("epoch", chunk.epoch)
                dataMap.putAsset("audio", Asset.createFromBytes(rawAudioBytes))
            }.asPutDataRequest().setUrgent()
            dataClient.putDataItem(req).await()
            Log.i(TAG, "Spooled chunk ${chunk.chunkId} via DataClient Asset fallback")
            true
        } catch (e: Exception) {
            Log.w(TAG, "DataClient spool failed for ${chunk.chunkId}: ${e.javaClass.simpleName}")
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
        private const val TAG = "WatchDataLayerSync"
        private const val ACK_WAIT_TIMEOUT_MS = 6_000L
        const val PHONE_CAPABILITY = "tday_phone_collector"
        const val PATH_CHUNK = "/voice/chunk"
        const val PATH_CHUNK_ASSET_PREFIX = "/voice/chunk_asset/"
        const val PATH_ACK = "/voice/ack"
        const val PATH_TRANSCRIBED = "/voice/transcribed"
        const val PATH_REVOKE_RECENT = "/voice/revoke_recent"
        const val PATH_VAD_STATE = "/voice/vad_state"

        object WatchVadState {
            const val ACTIVE = "ACTIVE"
            const val STOPPED_USER = "STOPPED_USER"
            const val STOPPED_BATTERY = "STOPPED_BATTERY"
            const val STOPPED_OFF_BODY = "STOPPED_OFF_BODY"
        }

        fun buildVadStatePayload(
            state: String,
            batteryPct: Int,
            timestampUtc: Long = System.currentTimeMillis(),
        ): ByteArray {
            val safeState = state.replace("\\", "\\\\").replace("\"", "\\\"")
            val safeBattery = batteryPct.coerceIn(0, 100)
            return """{"state":"$safeState","batteryPct":$safeBattery,"timestampUtc":$timestampUtc}"""
                .toByteArray(Charsets.UTF_8)
        }

        private val syncMutex = Mutex()
        private val coordinatorScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        private val pendingAckWaiters = ConcurrentHashMap<String, CompletableDeferred<Boolean>>()

        @Volatile
        private var listenersRegistered = false

        private val _phoneReachableFlow = MutableStateFlow(false)
        val phoneReachableFlow: StateFlow<Boolean> = _phoneReachableFlow.asStateFlow()

        fun onAckReceived(context: Context, chunkId: String) {
            pendingAckWaiters.remove(chunkId)?.complete(true)
            coordinatorScope.launch {
                try {
                    val uri = Uri.parse("wear://*$PATH_CHUNK_ASSET_PREFIX$chunkId")
                    Wearable.getDataClient(context.applicationContext)
                        .deleteDataItems(uri, DataClient.FILTER_PREFIX)
                        .await()
                } catch (_: Exception) {
                }
            }
        }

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
