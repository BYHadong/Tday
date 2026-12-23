package com.byhadong.tday.wear.audio

/**
 * On-device energy + hangover Voice Activity Detector (sampled every 250ms).
 * Tracks whether any speech frames occurred in the current rolling chunk so
 * zero-speech chunks are zero-wiped instead of queued as empty silence.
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

    fun resetForNextChunk() {
        hasSpeechInCurrentChunk = false
        speechFrameCountInChunk = 0
        lastSpeechTimestampMs = Long.MIN_VALUE
    }

    companion object {
        const val SAMPLE_INTERVAL_MS: Long = 250L
        const val DEFAULT_SPEECH_THRESHOLD: Int = 1200
        const val DEFAULT_HANGOVER_MS: Long = 4_000L
    }
}
