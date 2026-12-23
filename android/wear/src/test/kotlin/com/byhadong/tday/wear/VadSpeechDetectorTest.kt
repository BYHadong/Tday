package com.byhadong.tday.wear

import com.byhadong.tday.wear.audio.VadSpeechDetector
import com.byhadong.tday.wear.model.VoiceCaptureMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VadSpeechDetectorTest {

    @Test
    fun defaultCaptureModeIsVad() {
        assertEquals(VoiceCaptureMode.VAD, VoiceCaptureMode.fromWireName(null))
        assertEquals(VoiceCaptureMode.VAD, VoiceCaptureMode.fromWireName("unknown"))
        assertEquals(VoiceCaptureMode.ONE_TAP, VoiceCaptureMode.fromWireName("oneTap"))
        assertEquals(VoiceCaptureMode.SESSION, VoiceCaptureMode.fromWireName("session"))
    }

    @Test
    fun zeroSpeechChunkMarksNoSpeechForSilenceSkip() {
        val vad = VadSpeechDetector(speechThresholdAmplitude = 1200, hangoverMs = 4000L)
        assertFalse(vad.onAmplitudeSample(200, 1000L))
        assertFalse(vad.onAmplitudeSample(500, 1250L))
        assertFalse(vad.onAmplitudeSample(1199, 1500L))
        assertFalse(vad.hasSpeechInCurrentChunk)
        assertEquals(0, vad.speechFrameCountInChunk)
    }

    @Test
    fun speechTriggers4000msHangoverAndResetsCleanly() {
        val vad = VadSpeechDetector(speechThresholdAmplitude = 1200, hangoverMs = 4000L)
        // Speech detected at t=1000ms
        assertTrue(vad.onAmplitudeSample(1500, 1000L))
        assertTrue(vad.hasSpeechInCurrentChunk)
        assertEquals(1, vad.speechFrameCountInChunk)

        // Silence within 4000ms hangover remains active
        assertTrue(vad.onAmplitudeSample(100, 3000L))
        assertTrue(vad.onAmplitudeSample(100, 5000L))

        // After 4000ms hangover expires -> inactive, but chunk still has speech
        assertFalse(vad.onAmplitudeSample(100, 5001L))
        assertTrue(vad.hasSpeechInCurrentChunk)

        // Reset for next 60s rolling chunk
        vad.resetForNextChunk()
        assertFalse(vad.hasSpeechInCurrentChunk)
        assertEquals(0, vad.speechFrameCountInChunk)
        assertFalse(vad.onAmplitudeSample(100, 5250L))
    }
}
