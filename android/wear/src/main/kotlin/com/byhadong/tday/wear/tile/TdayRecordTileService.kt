package com.byhadong.tday.wear.tile

import android.content.Context
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.ColorBuilders.argb
import androidx.wear.protolayout.DimensionBuilders.dp
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.ModifiersBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.protolayout.material.Button
import androidx.wear.protolayout.material.ButtonColors
import androidx.wear.protolayout.material.Text
import androidx.wear.protolayout.material.Typography
import androidx.wear.protolayout.material.layouts.PrimaryLayout
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import com.byhadong.tday.wear.audio.WearAudioRecorderService
import com.byhadong.tday.wear.data.ChunkRepository
import com.byhadong.tday.wear.ui.WearMainActivity
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/**
 * W-01 Quick Recording Tile: one-tap start/stop & today's count/status.
 */
class TdayRecordTileService : TileService() {

    override fun onTileRequest(requestParams: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> {
        val snapshot = WearAudioRecorderService.snapshot.value
        val todayCount = ChunkRepository.getInstance(applicationContext).getTodayCount()

        val launchAction = ActionBuilders.LaunchAction.Builder()
            .setAndroidActivity(
                ActionBuilders.AndroidActivity.Builder()
                    .setPackageName(packageName)
                    .setClassName(WearMainActivity::class.java.name)
                    .addKeyToExtraMapping(
                        WearMainActivity.EXTRA_TOGGLE_VAD,
                        ActionBuilders.booleanExtra(true),
                    )
                    .build(),
            )
            .build()

        val clickable = ModifiersBuilders.Clickable.Builder()
            .setId("toggle_record")
            .setOnClick(launchAction)
            .build()

        val statusLabel = when {
            snapshot.isRecording && snapshot.isMuted -> "MUTE · 오늘 ${todayCount}건"
            snapshot.isRecording -> "REC 중 · 오늘 ${todayCount}건"
            else -> "대기 · 오늘 ${todayCount}건"
        }

        val buttonText = if (snapshot.isRecording) "VAD 끄기" else "VAD 켜기"
        val buttonColor = if (snapshot.isRecording) 0xFFEF5350.toInt() else 0xFF38BDF8.toInt()

        val actionButton = Button.Builder(this, clickable)
            .setTextContent(buttonText)
            .setButtonColors(ButtonColors(buttonColor, 0xFFFFFFFF.toInt()))
            .setSize(dp(84f))
            .build()

        val layout = PrimaryLayout.Builder(requestParams.deviceConfiguration)
            .setPrimaryLabelTextContent(
                Text.Builder(this, "Tday 보이스")
                    .setTypography(Typography.TYPOGRAPHY_CAPTION1)
                    .setColor(argb(0xFFBAE6FD.toInt()))
                    .build(),
            )
            .setContent(actionButton)
            .setSecondaryLabelTextContent(
                Text.Builder(this, statusLabel)
                    .setTypography(Typography.TYPOGRAPHY_CAPTION2)
                    .setColor(argb(0xFFE2E8F0.toInt()))
                    .build(),
            )
            .build()

        val timeline = TimelineBuilders.Timeline.Builder()
            .addTimelineEntry(
                TimelineBuilders.TimelineEntry.Builder()
                    .setLayout(LayoutElementBuilders.Layout.Builder().setRoot(layout).build())
                    .build(),
            )
            .build()

        return Futures.immediateFuture(
            TileBuilders.Tile.Builder()
                .setResourcesVersion(RESOURCES_VERSION)
                .setFreshnessIntervalMillis(FRESHNESS_INTERVAL_MS)
                .setTileTimeline(timeline)
                .build(),
        )
    }

    override fun onTileResourcesRequest(
        requestParams: RequestBuilders.ResourcesRequest,
    ): ListenableFuture<ResourceBuilders.Resources> =
        Futures.immediateFuture(
            ResourceBuilders.Resources.Builder()
                .setVersion(RESOURCES_VERSION)
                .build(),
        )

    companion object {
        private const val RESOURCES_VERSION = "1"
        private const val FRESHNESS_INTERVAL_MS = 900_000L // 15 min; explicit updates fire on state transitions

        fun requestUpdate(context: Context) {
            getUpdater(context).requestUpdate(TdayRecordTileService::class.java)
        }
    }
}
