package com.byhadong.tday

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.google.android.gms.location.SleepSegmentEvent
import java.util.concurrent.Executors

/**
 * Receives Google Play Services Activity Recognition [SleepSegmentEvent] updates
 * and persists them off the main thread in encrypted app-private storage.
 */
class TdaySleepSegmentReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!SleepSegmentEvent.hasEvents(intent)) return
        val pending = goAsync()
        val appContext = context.applicationContext
        val events = try {
            SleepSegmentEvent.extractEvents(intent)
        } catch (_: Exception) {
            pending.finish()
            return
        }
        executor.execute {
            try {
                TdaySleepDetector.persistSleepSegments(appContext, events)
            } catch (_: Exception) {
                // Swallow storage errors to avoid receiver crashes; no PII logged.
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private val executor = Executors.newSingleThreadExecutor()
    }
}
