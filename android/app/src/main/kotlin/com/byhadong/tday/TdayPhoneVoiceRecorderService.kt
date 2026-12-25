package com.byhadong.tday

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.io.File
import java.util.UUID
import kotlin.math.sqrt

/**
 * Optional Phone-side 2-Stage Gated VAD voice collector (offloads watch battery
 * during long stationary meetings/desk work and seals chunks directly into [PhoneAudioVault]).
 */
class TdayPhoneVoiceRecorderService : Service() {

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var mediaRecorder: MediaRecorder? = null
    private var sentinelRecord: AudioRecord? = null
    private var currentRawFile: File? = null
    private var sessionId: String = ""
    private var chunkSeq: Int = 0
    private var chunkStartedAtMs: Long = 0L
    private var lastSpeechMs: Long = Long.MIN_VALUE
    private var noiseFloorRms: Float = 160f
    private var workerJob: Job? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        workerJob?.cancel()
        serviceScope.cancel()
        releaseRecorder()
        releaseSentinel()
        isRecordingState = false
        isSpeechActiveState = false
        if (!isBackupEnabledState) {
            vadState = VadBatonState.OFF
        } else if (vadState == VadBatonState.RECORDING) {
            vadState = VadBatonState.ARMED_STANDBY
        }
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        when (intent?.action) {
            ACTION_START -> handleStartOrBatonPass()
            ACTION_STOP -> stopBackupAndRelease()
            ACTION_WATCH_VAD_STATE -> handleWatchVadState(
                state = intent.getStringExtra(EXTRA_WATCH_STATE) ?: "",
                batteryPct = intent.getIntExtra(EXTRA_WATCH_BATTERY_PCT, -1).takeIf { it >= 0 },
                timestampUtc = intent.getLongExtra(EXTRA_WATCH_TIMESTAMP_UTC, 0L),
            )
            ACTION_WATCH_DISCONNECTED -> handleWatchDisconnected()
        }
        return START_NOT_STICKY
    }

    private fun handleStartOrBatonPass() {
        isBackupEnabledState = true
        if (watchVadActiveState) {
            enterArmedStandby()
        } else {
            startVad()
        }
    }

    private fun handleWatchVadState(state: String, batteryPct: Int?, timestampUtc: Long) {
        updateWatchVadSnapshot(state = state, batteryPct = batteryPct, timestampUtc = timestampUtc)
        if (!isBackupEnabledState) {
            stopSelf()
            return
        }
        if (state == WATCH_STATE_ACTIVE) {
            if (isRecordingState || vadState == VadBatonState.RECORDING) {
                enterArmedStandby()
            } else {
                vadState = VadBatonState.ARMED_STANDBY
            }
        } else if (state.startsWith("STOPPED_")) {
            if (!isRecordingState) {
                startVad()
            }
        }
    }

    private fun handleWatchDisconnected() {
        updateWatchVadSnapshot(state = WATCH_STATE_DISCONNECTED, batteryPct = watchBatteryPctState, timestampUtc = System.currentTimeMillis())
        if (!isBackupEnabledState) {
            stopSelf()
            return
        }
        if (!isRecordingState) {
            startVad()
        }
    }

    /**
     * Releases the phone microphone completely while staying logically armed
     * for automatic takeover if the Watch VAD stops or disconnects.
     */
    private fun enterArmedStandby() {
        workerJob?.cancel()
        workerJob = null
        releaseSentinel()
        finalizeEncoderChunk()
        isRecordingState = false
        isSpeechActiveState = false
        vadState = VadBatonState.ARMED_STANDBY
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startVad() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            isBackupEnabledState = false
            vadState = VadBatonState.OFF
            stopSelf()
            return
        }
        if (isRecordingState) {
            vadState = VadBatonState.RECORDING
            return
        }

        val notif = buildNotification("폰 백업 녹음 중 · 저전력 VAD 감시")
        val startedForeground = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(NOTIFICATION_ID, notif)
            }
            true
        } catch (_: Exception) {
            // Android 12+ may disallow background microphone FGS start without user interaction.
            false
        }
        if (!startedForeground) {
            isRecordingState = false
            isSpeechActiveState = false
            vadState = if (isBackupEnabledState) VadBatonState.ARMED_STANDBY else VadBatonState.OFF
            stopSelf()
            return
        }

        sessionId = UUID.randomUUID().toString()
        chunkSeq = 0
        lastSpeechMs = Long.MIN_VALUE
        isBackupEnabledState = true
        isRecordingState = true
        isSpeechActiveState = false
        vadState = VadBatonState.RECORDING

        workerJob?.cancel()
        workerJob = serviceScope.launch {
            while (isActive && isRecordingState) {
                if (mediaRecorder == null) {
                    val now = System.currentTimeMillis()
                    if (sniffPcmWindow()) {
                        lastSpeechMs = now
                        isSpeechActiveState = true
                        startEncoderChunk()
                        continue
                    }
                    isSpeechActiveState = false
                    delay(1_200L)
                    continue
                }

                delay(1_000L)
                val now = System.currentTimeMillis()
                val amp = try {
                    mediaRecorder?.maxAmplitude ?: 0
                } catch (_: Exception) {
                    0
                }
                if (amp >= 700) {
                    lastSpeechMs = now
                    isSpeechActiveState = true
                } else if (now - lastSpeechMs >= 4_000L) {
                    isSpeechActiveState = false
                    finalizeEncoderChunk()
                    continue
                }
                if (now - chunkStartedAtMs >= 60_000L) {
                    finalizeEncoderChunk()
                    if (isSpeechActiveState) {
                        startEncoderChunk()
                    }
                }
            }
        }
    }

    private fun stopBackupAndRelease() {
        isBackupEnabledState = false
        vadState = VadBatonState.OFF
        workerJob?.cancel()
        workerJob = null
        releaseSentinel()
        finalizeEncoderChunk()
        isRecordingState = false
        isSpeechActiveState = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    @SuppressLint("MissingPermission")
    private fun sniffPcmWindow(): Boolean {
        val sampleRate = 8_000
        val samples = 2_800
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        ).coerceAtLeast(samples * 2)
        val record = sentinelRecord ?: try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuf,
            ).also { sentinelRecord = it }
        } catch (_: Exception) {
            return false
        }
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            releaseSentinel()
            return false
        }
        return try {
            record.startRecording()
            val pcm = ShortArray(samples)
            var read = 0
            while (read < samples) {
                val n = record.read(pcm, read, samples - read)
                if (n <= 0) break
                read += n
            }
            record.stop()
            if (read <= 1) return false
            var sumSq = 0.0
            var crossings = 0
            var prev = pcm[0] >= 0
            for (i in 0 until read) {
                val v = pcm[i].toInt()
                sumSq += v.toDouble() * v.toDouble()
                val sign = v >= 0
                if (i > 0 && sign != prev) crossings++
                prev = sign
            }
            val rms = sqrt(sumSq / read).toFloat()
            val zcr = crossings.toFloat() / (read - 1)
            val gate = maxOf(350f, noiseFloorRms * 2.5f)
            val speech = rms >= gate && zcr in 0.02f..0.60f
            if (!speech) {
                noiseFloorRms = (0.90f * noiseFloorRms + 0.10f * rms).coerceIn(80f, 1100f)
            }
            speech
        } catch (_: Exception) {
            releaseSentinel()
            false
        }
    }

    private fun startEncoderChunk() {
        releaseSentinel()
        releaseRecorder()
        chunkSeq += 1
        chunkStartedAtMs = System.currentTimeMillis()
        val rawFile = File(cacheDir, "phone_vad_${sessionId}_$chunkSeq.ogg")
        currentRawFile = rawFile
        val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(this)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }
        try {
            recorder.setAudioSource(MediaRecorder.AudioSource.MIC)
            recorder.setOutputFormat(MediaRecorder.OutputFormat.OGG)
            recorder.setAudioEncoder(MediaRecorder.AudioEncoder.OPUS)
            recorder.setAudioChannels(1)
            recorder.setAudioSamplingRate(16_000)
            recorder.setAudioEncodingBitRate(12_000)
            recorder.setOutputFile(rawFile.absolutePath)
            recorder.prepare()
            recorder.start()
            mediaRecorder = recorder
        } catch (_: Exception) {
            recorder.release()
            mediaRecorder = null
        }
    }

    private fun finalizeEncoderChunk() {
        val rawFile = currentRawFile
        val seq = chunkSeq
        val startedAt = chunkStartedAtMs
        currentRawFile = null
        releaseRecorder()
        if (rawFile == null || !rawFile.exists() || rawFile.length() == 0L) return

        try {
            val rawBytes = rawFile.readBytes()
            val sha = PhoneAudioVault.sha256Hex(rawBytes)
            val chunkId = "phone_${sessionId}_$seq"
            val header = JSONObject().apply {
                put("chunkId", chunkId)
                put("sessionId", sessionId)
                put("chunkSeq", seq)
                put("captureMode", "vad")
                put("startedAtUtcMs", startedAt)
                put("durationMs", (System.currentTimeMillis() - startedAt).coerceAtLeast(1L))
                put("byteSize", rawBytes.size)
                put("audioByteSize", rawBytes.size)
                put("audioSha256", sha)
                put("sha256", sha)
                put("keyVersion", 1)
                put("epoch", 1L)
            }
            PhoneAudioVault(applicationContext).sealChunk(header, rawBytes)
            rawBytes.fill(0)
            savedChunkCountState += 1
        } catch (_: Exception) {
        } finally {
            rawFile.delete()
        }
    }

    private fun releaseSentinel() {
        try {
            sentinelRecord?.stop()
        } catch (_: Exception) {
        }
        try {
            sentinelRecord?.release()
        } catch (_: Exception) {
        }
        sentinelRecord = null
    }

    private fun releaseRecorder() {
        try {
            mediaRecorder?.stop()
        } catch (_: Exception) {
        }
        try {
            mediaRecorder?.release()
        } catch (_: Exception) {
        }
        mediaRecorder = null
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Tday 폰 저전력 VAD",
            NotificationManager.IMPORTANCE_LOW,
        )
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(text: String): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stopIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, TdayPhoneVoiceRecorderService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("Tday")
            .setContentText(text)
            .setOngoing(true)
            .setContentIntent(openIntent)
            .addAction(0, "중지", stopIntent)
            .build()
    }

    enum class VadBatonState(val wireName: String) {
        OFF("off"),
        ARMED_STANDBY("armed_standby"),
        RECORDING("recording"),
    }

    companion object {
        const val ACTION_START = "com.byhadong.tday.action.PHONE_VAD_START"
        const val ACTION_STOP = "com.byhadong.tday.action.PHONE_VAD_STOP"
        const val ACTION_WATCH_VAD_STATE = "com.byhadong.tday.action.WATCH_VAD_STATE"
        const val ACTION_WATCH_DISCONNECTED = "com.byhadong.tday.action.WATCH_DISCONNECTED"
        const val EXTRA_WATCH_STATE = "watch_state"
        const val EXTRA_WATCH_BATTERY_PCT = "watch_battery_pct"
        const val EXTRA_WATCH_TIMESTAMP_UTC = "watch_timestamp_utc"
        const val WATCH_STATE_ACTIVE = "ACTIVE"
        const val WATCH_STATE_DISCONNECTED = "DISCONNECTED"
        private const val CHANNEL_ID = "tday_phone_vad"
        private const val NOTIFICATION_ID = 42820

        @Volatile
        var vadState: VadBatonState = VadBatonState.OFF
            private set

        @Volatile
        var isBackupEnabledState: Boolean = false
            private set

        @Volatile
        var isRecordingState: Boolean = false
            private set

        @Volatile
        var isSpeechActiveState: Boolean = false
            private set

        @Volatile
        var savedChunkCountState: Int = 0
            private set

        @Volatile
        var watchVadActiveState: Boolean = false
            private set

        @Volatile
        var watchBatteryPctState: Int? = null
            private set

        @Volatile
        var watchVadReasonState: String? = null
            private set

        @Volatile
        var watchVadTimestampUtcState: Long = 0L
            private set

        fun updateWatchVadSnapshot(state: String, batteryPct: Int?, timestampUtc: Long) {
            watchVadReasonState = state
            watchVadActiveState = state == WATCH_STATE_ACTIVE
            if (batteryPct != null && batteryPct in 0..100) {
                watchBatteryPctState = batteryPct
            }
            if (timestampUtc > 0L) {
                watchVadTimestampUtcState = timestampUtc
            }
        }

        fun enableBackup(context: Context) {
            isBackupEnabledState = true
            if (watchVadActiveState) {
                // Watch VAD is currently active: stay in ARMED_STANDBY with mic released.
                if (isRecordingState) {
                    val intent = Intent(context, TdayPhoneVoiceRecorderService::class.java).apply {
                        action = ACTION_WATCH_VAD_STATE
                        putExtra(EXTRA_WATCH_STATE, WATCH_STATE_ACTIVE)
                        watchBatteryPctState?.let { putExtra(EXTRA_WATCH_BATTERY_PCT, it) }
                        putExtra(EXTRA_WATCH_TIMESTAMP_UTC, watchVadTimestampUtcState)
                    }
                    try {
                        context.startService(intent)
                    } catch (_: Exception) {
                    }
                }
                vadState = VadBatonState.ARMED_STANDBY
                isRecordingState = false
                isSpeechActiveState = false
            } else {
                vadState = VadBatonState.RECORDING
                val intent = Intent(context, TdayPhoneVoiceRecorderService::class.java).apply {
                    action = ACTION_START
                }
                try {
                    ContextCompat.startForegroundService(context, intent)
                } catch (_: Exception) {
                    vadState = VadBatonState.ARMED_STANDBY
                    isRecordingState = false
                }
            }
        }

        fun disableBackup(context: Context) {
            val wasRecording = isRecordingState
            isBackupEnabledState = false
            vadState = VadBatonState.OFF
            isRecordingState = false
            isSpeechActiveState = false
            if (wasRecording) {
                val intent = Intent(context, TdayPhoneVoiceRecorderService::class.java).apply {
                    action = ACTION_STOP
                }
                try {
                    context.startService(intent)
                } catch (_: Exception) {
                }
            }
        }

        fun onWatchVadStateReceived(
            context: Context,
            state: String,
            batteryPct: Int?,
            timestampUtc: Long,
        ) {
            updateWatchVadSnapshot(state = state, batteryPct = batteryPct, timestampUtc = timestampUtc)
            if (!isBackupEnabledState) return
            val intent = Intent(context, TdayPhoneVoiceRecorderService::class.java).apply {
                action = ACTION_WATCH_VAD_STATE
                putExtra(EXTRA_WATCH_STATE, state)
                if (batteryPct != null && batteryPct in 0..100) {
                    putExtra(EXTRA_WATCH_BATTERY_PCT, batteryPct)
                }
                putExtra(EXTRA_WATCH_TIMESTAMP_UTC, timestampUtc)
            }
            if (state == WATCH_STATE_ACTIVE) {
                if (isRecordingState) {
                    try {
                        context.startService(intent)
                    } catch (_: Exception) {
                    }
                }
                vadState = VadBatonState.ARMED_STANDBY
            } else if (state.startsWith("STOPPED_")) {
                if (!isRecordingState) {
                    try {
                        ContextCompat.startForegroundService(context, intent)
                    } catch (_: Exception) {
                        vadState = VadBatonState.ARMED_STANDBY
                    }
                }
            }
        }

        fun onWatchDisconnected(context: Context) {
            updateWatchVadSnapshot(
                state = WATCH_STATE_DISCONNECTED,
                batteryPct = watchBatteryPctState,
                timestampUtc = System.currentTimeMillis(),
            )
            if (!isBackupEnabledState || isRecordingState) return
            val intent = Intent(context, TdayPhoneVoiceRecorderService::class.java).apply {
                action = ACTION_WATCH_DISCONNECTED
            }
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Exception) {
                vadState = VadBatonState.ARMED_STANDBY
            }
        }

        fun currentStatusMap(): Map<String, Any?> = mapOf(
            "isRecording" to isRecordingState,
            "isSpeechActive" to isSpeechActiveState,
            "savedChunkCount" to savedChunkCountState,
            "vadState" to vadState.wireName,
            "watchVadActive" to watchVadActiveState,
            "watchBatteryPct" to watchBatteryPctState,
        )
    }
}
