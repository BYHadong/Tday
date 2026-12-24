package com.byhadong.tday.wear.audio

import kotlin.math.sqrt

/**
 * Dual-stage Voice Activity Detector:
 * - Stage 1 (`analyzePcm16Mono`): runs on duty-cycled 8 kHz PCM buffers with adaptive
 *   noise-floor EMA and zero-crossing rate (ZCR) filtering to reject desk thumps and hiss
 *   while keeping MediaRecorder & Opus encoder completely OFF during silence.
 * - Stage 2 (`onAmplitudeSample`): runs at 1 Hz during active MediaRecorder encoding so
 *   tail recording cuts off immediately once `silenceElapsedMs` exceeds hangover.
 */
class VadSpeechDetector(
    private val speechThresholdAmplitude: Int = DEFAULT_SPEECH_THRESHOLD,
    private val hangoverMs: Long = DEFAULT_HANGOVER_MS,
) {
    private var lastSpeechTimestampMs: Long = Long.MIN_VALUE
    var hasSpeechInCurrentChunk: Boolean = false
        private set

    var speechFrameCountInChunk: Int = 0
        private set

    var noiseFloorRms: Float = INITIAL_NOISE_FLOOR_RMS
        private set

    fun onAmplitudeSample(amplitude: Int, timestampMs: Long): Boolean {
        val aboveThreshold = amplitude >= speechThresholdAmplitude
        if (aboveThreshold) {
            lastSpeechTimestampMs = timestampMs
            hasSpeechInCurrentChunk = true
            speechFrameCountInChunk += 1
            return true
        }
        if (lastSpeechTimestampMs != Long.MIN_VALUE &&
            timestampMs - lastSpeechTimestampMs <= hangoverMs
        ) {
            return true
        }
        return false
    }

    /**
     * Evaluates an 8 kHz 16-bit mono PCM window.
     * Requires both adaptive RMS energy above noise floor and voice-band ZCR (0.02..0.60).
     */
    fun analyzePcm16Mono(
        samples: ShortArray,
        count: Int,
        timestampMs: Long,
        pcmRmsThreshold: Int = DEFAULT_PCM_RMS_THRESHOLD,
    ): Boolean {
        val n = minOf(count, samples.size)
        if (n <= 1) return false

        var sumSq = 0.0
        var zeroCrossings = 0
        var prevSign = samples[0] >= 0
        for (i in 0 until n) {
            val s = samples[i].toInt()
            sumSq += s.toDouble() * s.toDouble()
            val sign = s >= 0
            if (i > 0 && sign != prevSign) {
                zeroCrossings++
            }
            prevSign = sign
        }

        val rms = sqrt(sumSq / n).toFloat()
        val zcr = zeroCrossings.toFloat() / (n - 1)
        val adaptiveGate = maxOf(pcmRmsThreshold.toFloat(), noiseFloorRms * 2.5f)
        val isVoiceBand = zcr in 0.02f..0.60f
        val isSpeech = rms >= adaptiveGate && isVoiceBand

        if (isSpeech) {
            lastSpeechTimestampMs = timestampMs
            hasSpeechInCurrentChunk = true
            speechFrameCountInChunk += 1
            return true
        }

        noiseFloorRms = (0.90f * noiseFloorRms + 0.10f * rms).coerceIn(80f, 1100f)
        return false
    }

    fun silenceElapsedMs(nowMs: Long): Long {
        if (lastSpeechTimestampMs == Long.MIN_VALUE) return 0L
        return (nowMs - lastSpeechTimestampMs).coerceAtLeast(0L)
    }

    fun markSpeechAt(timestampMs: Long) {
        lastSpeechTimestampMs = timestampMs
        hasSpeechInCurrentChunk = true
        speechFrameCountInChunk += 1
    }

    fun resetForNextChunk() {
        hasSpeechInCurrentChunk = false
        speechFrameCountInChunk = 0
        lastSpeechTimestampMs = Long.MIN_VALUE
    }

    companion object {
        const val SAMPLE_INTERVAL_MS: Long = 1_000L
        const val DEFAULT_SPEECH_THRESHOLD: Int = 700
        const val DEFAULT_PCM_RMS_THRESHOLD: Int = 350
        const val DEFAULT_HANGOVER_MS: Long = 4_000L
        private const val INITIAL_NOISE_FLOOR_RMS: Float = 160f
    }
}
