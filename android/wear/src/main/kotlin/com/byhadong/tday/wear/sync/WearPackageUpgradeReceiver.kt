package com.byhadong.tday.wear.sync

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import androidx.wear.tiles.TileService
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import com.byhadong.tday.wear.BuildConfig
import com.byhadong.tday.wear.complication.TdayStatusComplicationService
import com.byhadong.tday.wear.tile.TdayRecordTileService

/**
 * Detects Wear OS app upgrades and device reboots, records the latest installed
 * version metadata, and refreshes active Tile / Complication surfaces.
 */
class WearPackageUpgradeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != Intent.ACTION_MY_PACKAGE_REPLACED &&
            action != Intent.ACTION_BOOT_COMPLETED
        ) {
            return
        }

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val prevCode = prefs.getInt(KEY_LAST_VERSION_CODE, 0)
        if (action == Intent.ACTION_MY_PACKAGE_REPLACED || BuildConfig.VERSION_CODE > prevCode) {
            prefs.edit()
                .putInt(KEY_LAST_VERSION_CODE, BuildConfig.VERSION_CODE)
                .putString(KEY_LAST_VERSION_NAME, BuildConfig.VERSION_NAME)
                .putLong(KEY_LAST_UPGRADED_AT_MS, System.currentTimeMillis())
                .apply()
        }

        try {
            TileService.getUpdater(context).requestUpdate(TdayRecordTileService::class.java)
        } catch (_: Exception) {
        }
        try {
            ComplicationDataSourceUpdateRequester
                .create(
                    context,
                    ComponentName(context, TdayStatusComplicationService::class.java),
                )
                .requestUpdateAll()
        } catch (_: Exception) {
        }
    }

    companion object {
        private const val PREFS_NAME = "tday_wear_meta"
        private const val KEY_LAST_VERSION_CODE = "last_wear_version_code"
        private const val KEY_LAST_VERSION_NAME = "last_wear_version_name"
        private const val KEY_LAST_UPGRADED_AT_MS = "last_wear_upgraded_at_ms"
    }
}
