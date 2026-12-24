package com.byhadong.tday.wear

import com.byhadong.tday.wear.audio.VadSpeechDetector
import com.byhadong.tday.wear.model.VoiceCaptureMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.sin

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
        val vad = VadSpeechDetector(speechThresholdAmplitude = 700, hangoverMs = 4000L)
        assertFalse(vad.onAmplitudeSample(200, 1000L))
        assertFalse(vad.onAmplitudeSample(500, 1250L))
        assertFalse(vad.onAmplitudeSample(699, 1500L))
        assertFalse(vad.hasSpeechInCurrentChunk)
        assertEquals(0, vad.speechFrameCountInChunk)
    }

    @Test
    fun speechTriggers4000msHangoverAndResetsCleanly() {
        val vad = VadSpeechDetector(speechThresholdAmplitude = 700, hangoverMs = 4000L)
        assertTrue(vad.onAmplitudeSample(1500, 1000L))
        assertTrue(vad.hasSpeechInCurrentChunk)
        assertEquals(1, vad.speechFrameCountInChunk)

        assertTrue(vad.onAmplitudeSample(100, 3000L))
        assertTrue(vad.onAmplitudeSample(100, 5000L))
        assertEquals(4000L, vad.silenceElapsedMs(5000L))

        assertFalse(vad.onAmplitudeSample(100, 5001L))
        assertEquals(4001L, vad.silenceElapsedMs(5001L))
        assertTrue(vad.hasSpeechInCurrentChunk)

        vad.resetForNextChunk()
        assertFalse(vad.hasSpeechInCurrentChunk)
        assertEquals(0, vad.speechFrameCountInChunk)
        assertFalse(vad.onAmplitudeSample(100, 5250L))
    }

    @Test
    fun analyzePcm16MonoAcceptsVoiceBandSineAndRejectsLowFreqThump() {
        val vad = VadSpeechDetector()
        // 500 Hz sine at 8000 Hz sample rate -> ZCR ~0.125 (in 0.02..0.60 voice band)
        val voice = ShortArray(2800) { i ->
            (2000.0 * sin(2.0 * PI * 500.0 * i / 8000.0)).toInt().toShort()
        }
        assertTrue(vad.analyzePcm16Mono(voice, voice.size, 1000L))
        assertTrue(vad.hasSpeechInCurrentChunk)

        // DC / low-freq desk thump (all positive values -> ZCR = 0.0 < 0.02)
        vad.resetForNextChunk()
        val thump = ShortArray(2800) { 2500 }
        assertFalse(vad.analyzePcm16Mono(thump, thump.size, 2000L))
        assertFalse(vad.hasSpeechInCurrentChunk)
    }
}
