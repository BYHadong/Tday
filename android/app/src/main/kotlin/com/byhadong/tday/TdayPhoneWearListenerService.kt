package com.byhadong.tday

import android.content.Context
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.ChannelClient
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
 * Receives `/voice/chunk` streams and `/voice/revoke_recent` commands from the
 * Wear OS companion (`:wear`), seals audio into [PhoneAudioVault], and replies
 * with `/voice/ack` or `/voice/transcribed`.
 */
class TdayPhoneWearListenerService : WearableListenerService() {
    private val ioExecutor = Executors.newSingleThreadExecutor()

    override fun onChannelOpened(channel: ChannelClient.Channel) {
        if (channel.path != PATH_VOICE_CHUNK) return
        ioExecutor.execute {
            handleIncomingChunk(channel)
        }
    }

    override fun onMessageReceived(messageEvent: MessageEvent) {
        if (messageEvent.path != PATH_REVOKE_RECENT) return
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

                val ack = JSONObject().apply {
                    put("chunkId", record.chunkId)
                    put("sha256", record.sha256)
                    put("audioSha256", record.audioSha256)
                    put("leaseDurationMs", DEFAULT_LEASE_MS)
                }
                Tasks.await(
                    Wearable.getMessageClient(applicationContext).sendMessage(
                        channel.nodeId,
                        PATH_VOICE_ACK,
                        ack.toString().toByteArray(Charsets.UTF_8),
                    ),
                )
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
        private const val PATH_VOICE_ACK = "/voice/ack"
        private const val PATH_VOICE_TRANSCRIBED = "/voice/transcribed"
        private const val PATH_REVOKE_RECENT = "/voice/revoke_recent"
        private const val WATCH_CAPABILITY = "tday_watch_recorder"
        private const val MAX_HEADER_BYTES = 64 * 1024
        private const val DEFAULT_LEASE_MS = 600_000L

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
