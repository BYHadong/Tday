package com.byhadong.tday

import android.content.Context
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.CapabilityInfo
import com.google.android.gms.wearable.ChannelClient
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

/**
 * Receives `/voice/chunk` ChannelClient streams, `/voice/chunk_asset/<chunkId>` DataClient
 * fallback items, and `/voice/revoke_recent` commands from the Wear OS companion (`:wear`),
 * seals audio into [PhoneAudioVault], and replies with `/voice/ack` or `/voice/transcribed`.
 */
class TdayPhoneWearListenerService : WearableListenerService() {
    private val ioExecutor = Executors.newSingleThreadExecutor()

    override fun onChannelOpened(channel: ChannelClient.Channel) {
        if (channel.path != PATH_VOICE_CHUNK) return
        ioExecutor.execute {
            handleIncomingChunk(channel)
        }
    }

    override fun onDataChanged(dataEvents: DataEventBuffer) {
        val pendingItems = mutableListOf<Pair<String?, org.json.JSONObject>>()
        val assetRefs = mutableListOf<com.google.android.gms.wearable.Asset>()

        for (event in dataEvents) {
            if (event.type != DataEvent.TYPE_CHANGED) continue
            val item = event.dataItem
            val path = item.uri.path ?: continue
            if (!path.startsWith(PATH_VOICE_CHUNK_ASSET_PREFIX)) continue
            val dataMap = DataMapItem.fromDataItem(item).dataMap
            val asset = dataMap.getAsset("audio") ?: continue
            val header = JSONObject().apply {
                put("chunkId", dataMap.getString("chunkId") ?: "")
                put("sessionId", dataMap.getString("sessionId") ?: "")
                put("chunkSeq", dataMap.getInt("chunkSeq", 0))
                put("captureMode", dataMap.getString("captureMode") ?: "vad")
                put("startedAtUtcMs", dataMap.getLong("startedAtUtcMs", System.currentTimeMillis()))
                put("durationMs", dataMap.getLong("durationMs", 0L))
                put("byteSize", dataMap.getLong("byteSize", 0L))
                put("audioByteSize", dataMap.getLong("audioByteSize", 0L))
                put("audioSha256", dataMap.getString("audioSha256") ?: "")
                put("sha256", dataMap.getString("sha256") ?: "")
                put("keyVersion", dataMap.getInt("keyVersion", 1))
                put("epoch", dataMap.getLong("epoch", 0L))
            }
            pendingItems.add(item.uri.host to header)
            assetRefs.add(asset)
        }

        if (pendingItems.isEmpty()) return
        ioExecutor.execute {
            val dataClient = Wearable.getDataClient(applicationContext)
            val vault = PhoneAudioVault(applicationContext)
            for (i in pendingItems.indices) {
                val (sourceNodeId, header) = pendingItems[i]
                val asset = assetRefs[i]
                try {
                    val fd = Tasks.await(dataClient.getFdForAsset(asset))
                    val audioBytes = fd.inputStream.use { readAll(it) }
                    val record = vault.sealChunk(header, audioBytes)
                    sendAckToWatch(sourceNodeId, record)
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to ingest DataItem voice chunk: ${e.javaClass.simpleName}")
                }
            }
        }
    }

    override fun onMessageReceived(messageEvent: MessageEvent) {
        when (messageEvent.path) {
            PATH_REVOKE_RECENT -> handleRevokeRecent(messageEvent)
            PATH_VOICE_VAD_STATE -> handleWatchVadState(messageEvent)
        }
    }

    override fun onCapabilityChanged(capabilityInfo: CapabilityInfo) {
        super.onCapabilityChanged(capabilityInfo)
        if (capabilityInfo.name == WATCH_CAPABILITY && capabilityInfo.nodes.isEmpty()) {
            TdayPhoneVoiceRecorderService.onWatchDisconnected(applicationContext)
        }
    }

    private fun handleWatchVadState(messageEvent: MessageEvent) {
        try {
            val payload = JSONObject(String(messageEvent.data, Charsets.UTF_8))
            val state = payload.optString("state", "").trim()
            if (state.isEmpty()) return
            val batteryPct = if (payload.has("batteryPct") && !payload.isNull("batteryPct")) {
                payload.optInt("batteryPct", -1).takeIf { it in 0..100 }
            } else {
                null
            }
            val timestampUtc = payload.optLong("timestampUtc", System.currentTimeMillis())
            TdayPhoneVoiceRecorderService.onWatchVadStateReceived(
                context = applicationContext,
                state = state,
                batteryPct = batteryPct,
                timestampUtc = timestampUtc,
            )
        } catch (e: Exception) {
            Log.w(TAG, "Failed to process /voice/vad_state: ${e.javaClass.simpleName}")
        }
    }

    private fun handleRevokeRecent(messageEvent: MessageEvent) {
        try {
            val payload = JSONObject(String(messageEvent.data, Charsets.UTF_8))
            val cutoffUtc = payload.optLong("cutoffUtc", 0L)
            val epoch = payload.optLong("epoch", 0L)
            val forceRevoke = payload.optBoolean("forceRevoke", false)
            val rawIds = payload.optString("chunkIds", "")
            val chunkIds = if (rawIds.isBlank()) {
                emptyList()
            } else {
                rawIds.split(",").map { it.trim() }.filter { it.isNotEmpty() }
            }
            PhoneAudioVault(applicationContext).revokeRecent(
                cutoffUtcMs = cutoffUtc,
                epoch = epoch,
                forceRevoke = forceRevoke,
                chunkIds = chunkIds,
            )
        } catch (e: Exception) {
            Log.w(TAG, "Failed to process revoke_recent: ${e.javaClass.simpleName}")
        }
    }

    private fun handleIncomingChunk(channel: ChannelClient.Channel) {
        val channelClient = Wearable.getChannelClient(applicationContext)
        try {
            val stream = Tasks.await(channelClient.getInputStream(channel))
            stream.use { input ->
                val lenBytes = readExact(input, 4)
                val headerLen = ByteBuffer.wrap(lenBytes).order(ByteOrder.BIG_ENDIAN).int
                if (headerLen <= 0 || headerLen > MAX_HEADER_BYTES) {
                    throw IllegalArgumentException("Invalid header length: $headerLen")
                }
                val headerBytes = readExact(input, headerLen)
                val header = JSONObject(String(headerBytes, Charsets.UTF_8))
                val audioBytes = readAll(input)

                val vault = PhoneAudioVault(applicationContext)
                val record = vault.sealChunk(header, audioBytes)
                sendAckToWatch(channel.nodeId, record)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to receive voice chunk: ${e.javaClass.simpleName}")
        } finally {
            try {
                Tasks.await(channelClient.close(channel))
            } catch (_: Exception) {
            }
        }
    }

    private fun sendAckToWatch(preferredNodeId: String?, record: PhoneAudioVault.ChunkRecord) {
        val ackBytes = JSONObject().apply {
            put("chunkId", record.chunkId)
            put("sha256", record.sha256)
            put("audioSha256", record.audioSha256)
            put("integrityVerified", true)
            put("leaseDurationMs", DEFAULT_LEASE_MS)
        }.toString().toByteArray(Charsets.UTF_8)

        val messageClient = Wearable.getMessageClient(applicationContext)
        val targets = linkedSetOf<String>()
        if (!preferredNodeId.isNullOrBlank()) {
            targets.add(preferredNodeId)
        }
        try {
            val capInfo = Tasks.await(
                Wearable.getCapabilityClient(applicationContext)
                    .getCapability(WATCH_CAPABILITY, CapabilityClient.FILTER_REACHABLE),
            )
            capInfo.nodes.forEach { targets.add(it.id) }
        } catch (_: Exception) {
        }
        try {
            val connected = Tasks.await(Wearable.getNodeClient(applicationContext).connectedNodes)
            connected.forEach { targets.add(it.id) }
        } catch (_: Exception) {
        }
        for (nodeId in targets) {
            try {
                Tasks.await(messageClient.sendMessage(nodeId, PATH_VOICE_ACK, ackBytes))
            } catch (_: Exception) {
            }
        }
    }

    private fun readExact(input: InputStream, count: Int): ByteArray {
        val buf = ByteArray(count)
        var offset = 0
        while (offset < count) {
            val read = input.read(buf, offset, count - offset)
            if (read < 0) throw IllegalStateException("Unexpected EOF reading $count bytes")
            offset += read
        }
        return buf
    }

    private fun readAll(input: InputStream): ByteArray {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(8192)
        while (true) {
            val read = input.read(buf)
            if (read < 0) break
            out.write(buf, 0, read)
        }
        return out.toByteArray()
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "TdayPhoneWearListener"
        private const val PATH_VOICE_CHUNK = "/voice/chunk"
        private const val PATH_VOICE_CHUNK_ASSET_PREFIX = "/voice/chunk_asset/"
        private const val PATH_VOICE_ACK = "/voice/ack"
        private const val PATH_VOICE_TRANSCRIBED = "/voice/transcribed"
        private const val PATH_VOICE_VAD_STATE = "/voice/vad_state"
        private const val PATH_REVOKE_RECENT = "/voice/revoke_recent"
        private const val PHONE_CAPABILITY = "tday_phone_collector"
        private const val WATCH_CAPABILITY = "tday_watch_recorder"
        private const val MAX_HEADER_BYTES = 64 * 1024
        private const val DEFAULT_LEASE_MS = 600_000L

        fun ensureLocalCapability(context: Context) {
            val appCtx = context.applicationContext
            val capabilities = try {
                appCtx.resources.getStringArray(R.array.android_wear_capabilities)
            } catch (_: Exception) {
                arrayOf(PHONE_CAPABILITY)
            }
            val targetCap = capabilities.firstOrNull { it.isNotBlank() } ?: PHONE_CAPABILITY
            try {
                Wearable.getCapabilityClient(appCtx)
                    .addLocalCapability(targetCap)
                    .addOnFailureListener {
                        // Ignore duplicate capability (4006) or missing Wear companion
                    }
            } catch (_: Exception) {
            }
        }

        fun sendTranscribedToWatches(
            context: Context,
            chunkId: String,
            sha256: String,
            audioSha256: String,
            transcribedAtUtcMs: Long,
        ) {
            try {
                val capInfo = Tasks.await(
                    Wearable.getCapabilityClient(context)
                        .getCapability(WATCH_CAPABILITY, CapabilityClient.FILTER_REACHABLE),
                )
                val payload = JSONObject().apply {
                    put("chunkId", chunkId)
                    put("sha256", sha256)
                    put("audioSha256", audioSha256)
                    put("integrityVerified", true)
                    put("transcribedAtUtcMs", transcribedAtUtcMs)
                }.toString().toByteArray(Charsets.UTF_8)

                val messageClient = Wearable.getMessageClient(context)
                for (node in capInfo.nodes) {
                    Tasks.await(messageClient.sendMessage(node.id, PATH_VOICE_TRANSCRIBED, payload))
                }
            } catch (e: Exception) {
                Log.w(TAG, "Failed to send /voice/transcribed: ${e.javaClass.simpleName}")
            }
        }
    }
}
