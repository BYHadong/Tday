package com.byhadong.tday.wear

import com.byhadong.tday.wear.model.RecorderSnapshot
import com.byhadong.tday.wear.model.SyncProgress
import com.byhadong.tday.wear.sync.WatchDataLayerSync
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WatchSyncProgressAndVadStateTest {

    @Test
    fun syncProgressComputesRemainingAndClampedFraction() {
        val empty = SyncProgress(isSyncing = false, sentCount = 0, totalCount = 0)
        assertEquals(0, empty.remainingCount)
        assertEquals(0f, empty.fraction, 0.0001f)

        val mid = SyncProgress(isSyncing = true, sentCount = 2, totalCount = 5, currentChunkId = "s1_3")
        assertEquals(3, mid.remainingCount)
        assertEquals(0.4f, mid.fraction, 0.0001f)

        val over = SyncProgress(isSyncing = true, sentCount = 7, totalCount = 5, currentChunkId = "s1_5")
        assertEquals(0, over.remainingCount)
        assertEquals(1f, over.fraction, 0.0001f)
    }

    @Test
    fun recorderSnapshotExposesSyncProgressFraction() {
        val snap = RecorderSnapshot(
            isSyncing = true,
            syncSentCount = 3,
            syncTotalCount = 4,
            syncRemainingCount = 1,
            currentSyncChunkId = "s1_4",
        )
        assertEquals(0.75f, snap.syncProgressFraction, 0.0001f)
        assertEquals(1, snap.syncRemainingCount)
        assertEquals("s1_4", snap.currentSyncChunkId)
    }

    @Test
    fun buildVadStatePayloadEncodesExpectedFieldsAndClampsBattery() {
        val bytes = WatchDataLayerSync.buildVadStatePayload(
            state = WatchDataLayerSync.Companion.WatchVadState.STOPPED_BATTERY,
            batteryPct = 24,
            timestampUtc = 1_735_000_000_123L,
        )
        val text = bytes.toString(Charsets.UTF_8)
        assertTrue(text.contains("\"state\":\"STOPPED_BATTERY\""))
        assertTrue(text.contains("\"batteryPct\":24"))
        assertTrue(text.contains("\"timestampUtc\":1735000000123"))

        val clampedHigh = WatchDataLayerSync.buildVadStatePayload(
            state = WatchDataLayerSync.Companion.WatchVadState.ACTIVE,
            batteryPct = 140,
            timestampUtc = 100L,
        ).toString(Charsets.UTF_8)
        assertTrue(clampedHigh.contains("\"batteryPct\":100"))

        val clampedLow = WatchDataLayerSync.buildVadStatePayload(
            state = WatchDataLayerSync.Companion.WatchVadState.STOPPED_OFF_BODY,
            batteryPct = -5,
            timestampUtc = 200L,
        ).toString(Charsets.UTF_8)
        assertTrue(clampedLow.contains("\"batteryPct\":0"))
    }
}
