package com.byhadong.tday.wear.sync

import com.byhadong.tday.wear.audio.WearAudioRecorderService
import com.byhadong.tday.wear.data.ChunkRepository
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.WearableListenerService
import org.json.JSONObject

/**
 * Receives /voice/ack (grants ackLease), /voice/transcribed (unlocks Priority 1),
 * and /voice/revoke_recent (chunkId:epoch idempotent cascade revoke) from the phone.
 */
class TdayWearListenerService : WearableListenerService() {

    override fun onMessageReceived(messageEvent: MessageEvent) {
        super.onMessageReceived(messageEvent)
        val repository = ChunkRepository.getInstance(applicationContext)
        val payloadText = messageEvent.data.toString(Charsets.UTF_8)
        val json = try {
            JSONObject(payloadText)
        } catch (_: Exception) {
            return
        }

        when (messageEvent.path) {
            WatchDataLayerSync.PATH_ACK -> {
                val chunkId = json.optString("chunkId")
                val leaseDurationMs = json.optLong("leaseDurationMs", 600_000L)
                val integrityVerified = json.optBoolean("integrityVerified", false)
                if (chunkId.isNotEmpty()) {
                    if (integrityVerified) {
                        repository.markVerifiedAckAndDelete(chunkId)
                        WatchDataLayerSync.onAckReceived(applicationContext, chunkId)
                        WearAudioRecorderService.notifyExternalRepoUpdate(
                            applicationContext,
                            "폰 전송·검증 완료 (워치 파일 삭제됨)",
                        )
                    } else {
                        repository.grantAckLease(chunkId, leaseDurationMs = leaseDurationMs)
                        WatchDataLayerSync.onAckReceived(applicationContext, chunkId)
                        WearAudioRecorderService.notifyExternalRepoUpdate(
                            applicationContext,
                            "폰 전송 확인됨",
                        )
                    }
                }
            }
            WatchDataLayerSync.PATH_TRANSCRIBED -> {
                val chunkId = json.optString("chunkId")
                val transcribedAt = json.optLong("transcribedAtUtcMs", System.currentTimeMillis())
                val integrityVerified = json.optBoolean("integrityVerified", false)
                if (chunkId.isNotEmpty()) {
                    repository.markTranscribed(chunkId, transcribedAt, integrityVerified)
                    repository.runRetentionCleanup()
                    WearAudioRecorderService.notifyExternalRepoUpdate(
                        applicationContext,
                        "PC 전사 완료 확인됨",
                    )
                }
            }
            WatchDataLayerSync.PATH_REVOKE_RECENT -> {
                val forceRevoke = json.optBoolean("forceRevoke", false)
                val epoch = if (json.has("epoch")) json.optLong("epoch") else null
                repository.revokeRecent(
                    forceRevoke = forceRevoke,
                    requestEpoch = epoch,
                )
                WearAudioRecorderService.notifyExternalRepoUpdate(
                    applicationContext,
                    "최근 5분 삭제 반영됨",
                )
            }
        }
    }
}
