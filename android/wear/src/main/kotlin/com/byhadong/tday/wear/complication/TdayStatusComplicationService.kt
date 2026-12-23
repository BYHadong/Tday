package com.byhadong.tday.wear.complication

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.RangedValueComplicationData
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import androidx.wear.watchface.complications.datasource.SuspendingComplicationDataSourceService
import com.byhadong.tday.wear.audio.WearAudioRecorderService
import com.byhadong.tday.wear.data.ChunkRepository
import com.byhadong.tday.wear.policy.DeletionPolicyEngine
import com.byhadong.tday.wear.ui.WearMainActivity

/**
 * W-03 Watchface Complication: live state (IDLE / REC / MUTE) + tap shortcut into recording.
 */
class TdayStatusComplicationService : SuspendingComplicationDataSourceService() {

    override fun getPreviewData(type: ComplicationType): ComplicationData? =
        buildData(type, "IDLE", 0f)

    override suspend fun onComplicationRequest(request: ComplicationRequest): ComplicationData? {
        val snapshot = WearAudioRecorderService.snapshot.value
        val pendingBytes = ChunkRepository.getInstance(applicationContext).getPendingBytes()
        val usedMb = (pendingBytes / (1024f * 1024f)).coerceIn(0f, 256f)
        return buildData(request.complicationType, snapshot.complicationStatus.shortLabel, usedMb)
    }

    private fun buildData(
        type: ComplicationType,
        statusLabel: String,
        usedMb: Float,
    ): ComplicationData? {
        val tapIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, WearMainActivity::class.java).apply {
                putExtra(WearMainActivity.EXTRA_AUTO_START_ONETAP, true)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val text = PlainComplicationText.Builder(statusLabel).build()
        val title = PlainComplicationText.Builder("Tday").build()
        val desc = PlainComplicationText.Builder("Tday 음성 수집 상태: $statusLabel").build()

        return when (type) {
            ComplicationType.SHORT_TEXT ->
                ShortTextComplicationData.Builder(text, desc)
                    .setTitle(title)
                    .setTapAction(tapIntent)
                    .build()
            ComplicationType.RANGED_VALUE ->
                RangedValueComplicationData.Builder(
                    value = usedMb,
                    min = 0f,
                    max = (DeletionPolicyEngine.MAX_PENDING_QUEUE_BYTES / (1024f * 1024f)),
                    contentDescription = desc,
                )
                    .setText(text)
                    .setTitle(title)
                    .setTapAction(tapIntent)
                    .build()
            else -> null
        }
    }

    companion object {
        fun requestUpdate(context: Context) {
            val requester = ComplicationDataSourceUpdateRequester.create(
                context,
                ComponentName(context, TdayStatusComplicationService::class.java),
            )
            requester.requestUpdateAll()
        }
    }
}
