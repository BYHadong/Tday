package com.byhadong.tday.wear.audio

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.BatteryManager
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import com.byhadong.tday.wear.R
import com.byhadong.tday.wear.complication.TdayStatusComplicationService
import com.byhadong.tday.wear.crypto.WatchCryptoManager
import com.byhadong.tday.wear.data.ChunkRepository
import com.byhadong.tday.wear.model.RecorderSnapshot
import com.byhadong.tday.wear.model.VadPowerProfile
import com.byhadong.tday.wear.model.VoiceCaptureMode
import com.byhadong.tday.wear.policy.DeletionPolicyEngine
import com.byhadong.tday.wear.sync.WatchDataLayerSync
import com.byhadong.tday.wear.tile.TdayRecordTileService
import com.byhadong.tday.wear.ui.WearMainActivity
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID

/**
 * Android 14+ compliant foregroundServiceType="microphone" service.
 * Ultra-low-power 2-Stage Gated VAD:
 * - Stage 1 (Sentinel): duty-cycled 8 kHz PCM sniff (350 ms on / 1.5~3.5 s off), zero MediaRecorder/Opus/disk IO.
 * - Stage 2 (Encoder): 12 kbps Ogg/Opus MediaRecorder only when human voice is detected, cutting off early after 4~5 s silence.
 * - Screen-off 0 Hz UI wakeups, Off-wrist / Charger 0 mW hibernate, and coalesced 15-min/8-chunk radio sync.
 */
class WearAudioRecorderService : LifecycleService(), SensorEventListener {

    private lateinit var repository: ChunkRepository
    private lateinit var dataLayerSync: WatchDataLayerSync
    private val vadDetector = VadSpeechDetector()

    private var mediaRecorder: MediaRecorder? = null
    private var sentinelAudioRecord: AudioRecord? = null
    private var currentRawFile: File? = null
    private var currentSessionId: String = ""
    private var currentChunkSeq: Int = 0
    private var currentChunkStartedAtMs: Long = 0L
    private var sessionStartedAtMs: Long = 0L
    private var currentMode: VoiceCaptureMode = VoiceCaptureMode.VAD
    private var currentVadProfile: VadPowerProfile = VadPowerProfile.ECO
    private var isMuted: Boolean = false
    private var isOffBody: Boolean = false
    private var isCharging: Boolean = false
    private var isScreenInteractive: Boolean = true
    private var pendingSkippedSilentCount: Int = 0
    private val hibernateState = MutableStateFlow(false)
    private var lastAutoSyncAttemptMs: Long = 0L
    private var workerJob: Job? = null
    private var sensorManager: SensorManager? = null
    private var offBodySensor: Sensor? = null

    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: return
            val scale = (intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)).coerceAtLeast(1)
            val pct = (level * 100) / scale
            val plugged = (intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0)
            val wasCharging = isCharging
            isCharging = plugged
            updateSnapshot { copy(batteryPercent = pct) }
            if (_snapshot.value.isRecording && DeletionPolicyEngine.shouldStopForBattery(pct)) {
                stopAndFinalize(
                    "배터리 ${pct}% 이하로 안전 종료됨",
                    vadStopState = WatchDataLayerSync.Companion.WatchVadState.STOPPED_BATTERY,
                )
                return
            }
            if (plugged && !wasCharging && repository.getUnsentCount() > 0) {
                lifecycleScope.launch(Dispatchers.IO) {
                    dataLayerSync.syncPendingChunks()
                }
            }
            evaluateHibernateState()
        }
    }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF -> isScreenInteractive = false
                Intent.ACTION_SCREEN_ON -> {
                    isScreenInteractive = true
                    if (_snapshot.value.isRecording || pendingSkippedSilentCount > 0) {
                        val totalSkipped = pendingSkippedSilentCount
                        updateSnapshot {
                            copy(
                                elapsedMs = if (isRecording) System.currentTimeMillis() - sessionStartedAtMs else elapsedMs,
                                skippedSilentCount = maxOf(skippedSilentCount, totalSkipped),
                            )
                        }
                    }
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        repository = ChunkRepository.getInstance(applicationContext)
        repository.runRetentionCleanup()
        dataLayerSync = WatchDataLayerSync(applicationContext, repository)
        WatchDataLayerSync.ensureConnectivityAutoFlush(applicationContext)
        isScreenInteractive = (getSystemService(POWER_SERVICE) as? PowerManager)?.isInteractive ?: true
        createNotificationChannel()
        registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        registerReceiver(
            screenReceiver,
            IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
            },
        )
        registerOffBodySensor()
        refreshCounts("대기 중")
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(batteryReceiver)
        } catch (_: Exception) {
        }
        try {
            unregisterReceiver(screenReceiver)
        } catch (_: Exception) {
        }
        try {
            sensorManager?.unregisterListener(this)
        } catch (_: Exception) {
        }
        workerJob?.cancel()
        releaseRecorderSafely()
        releaseSentinelSafely()
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        when (intent?.action) {
            ACTION_START -> {
                val mode = VoiceCaptureMode.fromWireName(intent.getStringExtra(EXTRA_MODE))
                startRecordingSession(mode)
            }
            ACTION_TOGGLE_VAD -> {
                if (_snapshot.value.isRecording) {
                    stopAndFinalize("VAD 수집 종료 및 전송")
                } else {
                    startRecordingSession(VoiceCaptureMode.VAD)
                }
            }
            ACTION_SET_VAD_PROFILE -> {
                val profile = VadPowerProfile.fromWireName(intent.getStringExtra(EXTRA_VAD_PROFILE))
                currentVadProfile = profile
                updateSnapshot {
                    copy(
                        vadProfile = profile,
                        lastStatusMessage = "VAD 프로파일: ${profile.labelKo}",
                    )
                }
            }
            ACTION_STOP -> stopAndFinalize("저장 후 종료됨")
            ACTION_STOP_AND_SEND -> stopAndSendNow()
            ACTION_TOGGLE_MUTE -> toggleMute()
            ACTION_REVOKE_RECENT -> {
                val forceRevoke = intent.getBooleanExtra(EXTRA_FORCE_REVOKE, false)
                revokeRecent(forceRevoke)
            }
            ACTION_SYNC_NOW -> triggerSyncNow()
        }
        return START_NOT_STICKY
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event?.sensor?.type != Sensor.TYPE_LOW_LATENCY_OFFBODY_DETECT) return
        val onBody = event.values.firstOrNull()?.let { it != 0f } ?: true
        isOffBody = !onBody
        evaluateHibernateState()
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun registerOffBodySensor() {
        try {
            val sm = getSystemService(SENSOR_SERVICE) as? SensorManager ?: return
            val sensor = sm.getDefaultSensor(Sensor.TYPE_LOW_LATENCY_OFFBODY_DETECT) ?: return
            sensorManager = sm
            offBodySensor = sensor
            sm.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        } catch (_: Exception) {
        }
    }

    private fun shouldHibernateNow(): Boolean =
        isMuted || (currentMode == VoiceCaptureMode.VAD && (isOffBody || isCharging))

    private fun updateHibernateSignal() {
        hibernateState.value = shouldHibernateNow()
    }

    private fun emitVadState(state: String, batteryPct: Int = readBatteryPercent()) {
        lifecycleScope.launch(Dispatchers.IO) {
            dataLayerSync.broadcastVadState(state = state, batteryPct = batteryPct)
        }
    }

    private fun evaluateHibernateState() {
        if (!_snapshot.value.isRecording || currentMode != VoiceCaptureMode.VAD) {
            updateHibernateSignal()
            return
        }
        val shouldHibernate = isOffBody || isCharging
        if (shouldHibernate && !_snapshot.value.isOffBodyPaused) {
            finalizeCurrentChunk(autoSync = false)
            releaseSentinelSafely()
            updateHibernateSignal()
            updateSnapshot {
                copy(
                    isOffBodyPaused = true,
                    isSentinelStandby = false,
                    isSpeechActive = false,
                    amplitudeLevel = 0f,
                    lastStatusMessage = if (isCharging) "충전 중 자동 절전 (0mW)" else "손목 탈착 자동 절전 (0mW)",
                )
            }
            if (isOffBody) {
                emitVadState(WatchDataLayerSync.Companion.WatchVadState.STOPPED_OFF_BODY)
            }
        } else if (!shouldHibernate && _snapshot.value.isOffBodyPaused) {
            updateHibernateSignal()
            updateSnapshot {
                copy(
                    isOffBodyPaused = false,
                    lastStatusMessage = "${currentVadProfile.labelKo} 감시 재개",
                )
            }
            emitVadState(WatchDataLayerSync.Companion.WatchVadState.ACTIVE)
        } else {
            updateHibernateSignal()
        }
    }

    private fun startRecordingSession(mode: VoiceCaptureMode) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            updateSnapshot { copy(lastStatusMessage = "마이크 권한이 필요합니다") }
            stopSelf()
            return
        }
        val batteryPct = readBatteryPercent()
        if (DeletionPolicyEngine.shouldStopForBattery(batteryPct)) {
            updateSnapshot { copy(batteryPercent = batteryPct, lastStatusMessage = "배터리 25% 이하 녹음 제한") }
            stopSelf()
            return
        }
        if (!repository.canAcceptChunk()) {
            updateSnapshot { copy(lastStatusMessage = "256 MB 대기열 상한 초과") }
            stopSelf()
            return
        }

        currentMode = mode
        isMuted = false
        pendingSkippedSilentCount = _snapshot.value.skippedSilentCount
        currentSessionId = UUID.randomUUID().toString()
        currentChunkSeq = 0
        sessionStartedAtMs = System.currentTimeMillis()
        lastAutoSyncAttemptMs = sessionStartedAtMs
        vadDetector.resetForNextChunk()
        updateHibernateSignal()

        startForeground(
            NOTIFICATION_ID,
            buildNotification("수집 중 (${mode.labelKo})"),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
        )

        Log.i(TAG, "Started FGS recording mode=${mode.wireName} profile=${currentVadProfile.wireName} session=$currentSessionId")
        val initialStandby = (mode == VoiceCaptureMode.VAD)
        if (!initialStandby) {
            startNextChunk(markSpeechAtStart = false)
        }
        startWorkerLoop()
        updateSnapshot {
            copy(
                isRecording = true,
                isMuted = false,
                mode = mode,
                vadProfile = currentVadProfile,
                elapsedMs = 0L,
                isSpeechActive = false,
                isSentinelStandby = initialStandby,
                isOffBodyPaused = false,
                batteryPercent = batteryPct,
                lastStatusMessage = if (initialStandby) "${currentVadProfile.labelKo} 감시 시작" else "${mode.labelKo} 녹음 시작",
            )
        }
        notifySurfaces()
        if (mode == VoiceCaptureMode.VAD) {
            emitVadState(WatchDataLayerSync.Companion.WatchVadState.ACTIVE, batteryPct)
        }
    }

    private fun startNextChunk(markSpeechAtStart: Boolean) {
        releaseRecorderSafely()
        releaseSentinelSafely()
        if (!repository.canAcceptChunk()) {
            stopAndFinalize("256 MB 상한 도달로 종료")
            return
        }
        vadDetector.resetForNextChunk()
        if (markSpeechAtStart) {
            vadDetector.markSpeechAt(System.currentTimeMillis())
        }
        currentChunkSeq += 1
        currentChunkStartedAtMs = System.currentTimeMillis()
        val rawFile = File(cacheDir, "raw_${currentSessionId}_$currentChunkSeq.ogg")
        currentRawFile = rawFile

        val recorder = MediaRecorder(this)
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
            updateSnapshot { copy(isSentinelStandby = false) }
        } catch (e: Exception) {
            Log.e(TAG, "MediaRecorder init failed: ${e.javaClass.simpleName}")
            recorder.release()
            mediaRecorder = null
            stopAndFinalize("오디오 인코더 초기화 실패")
        }
    }

    private fun finalizeCurrentChunk(autoSync: Boolean = true) {
        val rawFile = currentRawFile
        val chunkSeq = currentChunkSeq
        val startedAt = currentChunkStartedAtMs
        val hadSpeech = vadDetector.hasSpeechInCurrentChunk
        currentRawFile = null
        releaseRecorderSafely()

        if (rawFile == null || !rawFile.exists() || rawFile.length() == 0L) {
            return
        }

        if (currentMode == VoiceCaptureMode.VAD && !hadSpeech) {
            WatchCryptoManager.zeroWipeFile(rawFile)
            val skipped = _snapshot.value.skippedSilentCount + 1
            updateSnapshot { copy(skippedSilentCount = skipped) }
            Log.i(TAG, "VAD skipped silent chunk seq=$chunkSeq (totalSkipped=$skipped)")
            return
        }

        val chunkId = "${currentSessionId}_$chunkSeq"
        val durationMs = (System.currentTimeMillis() - startedAt).coerceAtLeast(1L)
        val record = repository.addEncryptedChunk(
            chunkId = chunkId,
            sessionId = currentSessionId,
            chunkSeq = chunkSeq,
            captureMode = currentMode,
            startedAtUtcMs = startedAt,
            durationMs = durationMs,
            rawAudioFile = rawFile,
        )
        if (record != null) {
            Log.i(TAG, "Sealed encrypted chunk id=$chunkId bytes=${record.byteSize} mode=${currentMode.wireName}")
            if (autoSync) {
                maybeCoalescedBatchSync()
            }
        }
    }

    private fun maybeCoalescedBatchSync() {
        val now = System.currentTimeMillis()
        val unsent = repository.getUnsentCount(now)
        val elapsedSinceSync = now - lastAutoSyncAttemptMs
        if (isCharging || unsent >= BATCH_SYNC_THRESHOLD_CHUNKS || elapsedSinceSync >= BATCH_SYNC_INTERVAL_MS) {
            lastAutoSyncAttemptMs = now
            lifecycleScope.launch(Dispatchers.IO) {
                dataLayerSync.syncPendingChunks()
            }
        }
    }

    private fun startWorkerLoop() {
        workerJob?.cancel()
        workerJob = lifecycleScope.launch(Dispatchers.Default) {
            var silenceRunStartMs = System.currentTimeMillis()
            while (isActive && _snapshot.value.isRecording) {
                if (shouldHibernateNow()) {
                    releaseSentinelSafely()
                    hibernateState.value = true
                    // Event-driven suspension (0 Hz polling) until mute/off-body/charging clears.
                    hibernateState.first { !it }
                    continue
                }

                // Stage 1: Duty-cycled 8 kHz PCM sentinel (MediaRecorder & Opus encoder completely OFF)
                if (currentMode == VoiceCaptureMode.VAD && mediaRecorder == null) {
                    val now = System.currentTimeMillis()
                    val speechFound = sniffSentinelWindow(now)
                    if (speechFound) {
                        silenceRunStartMs = now
                        startNextChunk(markSpeechAtStart = true)
                        refreshCounts("음성 감지 — 녹음 시작")
                        continue
                    }

                    pendingSkippedSilentCount += 1
                    val skipped = pendingSkippedSilentCount
                    val silentDuration = now - silenceRunStartMs
                    val sleepMs = if (silentDuration >= DEEP_ECO_AFTER_MS) {
                        currentVadProfile.deepEcoSleepMs
                    } else {
                        currentVadProfile.silenceSleepMs
                    }
                    if (isScreenInteractive) {
                        updateSnapshot {
                            copy(
                                elapsedMs = now - sessionStartedAtMs,
                                amplitudeLevel = 0f,
                                isSpeechActive = false,
                                isSentinelStandby = true,
                                skippedSilentCount = skipped,
                            )
                        }
                    }
                    delay(sleepMs)
                    continue
                }

                // Stage 2: Active MediaRecorder encoding at 1 Hz tick
                delay(VadSpeechDetector.SAMPLE_INTERVAL_MS)
                val now = System.currentTimeMillis()
                val rawAmp = try {
                    mediaRecorder?.maxAmplitude ?: 0
                } catch (_: Exception) {
                    0
                }

                if (currentMode == VoiceCaptureMode.VAD) {
                    val active = vadDetector.onAmplitudeSample(rawAmp, now)
                    val silenceMs = vadDetector.silenceElapsedMs(now)
                    if (now - currentChunkStartedAtMs >= CHUNK_DURATION_MS) {
                        finalizeCurrentChunk(autoSync = true)
                        if (active) {
                            startNextChunk(markSpeechAtStart = true)
                        } else {
                            silenceRunStartMs = now
                            updateSnapshot { copy(isSentinelStandby = true, isSpeechActive = false) }
                        }
                        refreshCounts("60초 청크 처리 완료")
                        continue
                    }
                    if (!active && silenceMs >= currentVadProfile.tailHangoverMs) {
                        // Early tail cut: immediately seal short speech & return to Stage 1 Sentinel
                        finalizeCurrentChunk(autoSync = true)
                        silenceRunStartMs = now
                        updateSnapshot {
                            copy(
                                isSentinelStandby = true,
                                isSpeechActive = false,
                                amplitudeLevel = 0f,
                            )
                        }
                        refreshCounts("발화 종료 — 초절전 감시 복귀")
                        continue
                    }
                    if (isScreenInteractive) {
                        updateSnapshot {
                            copy(
                                elapsedMs = now - sessionStartedAtMs,
                                amplitudeLevel = (rawAmp / 32767f).coerceIn(0f, 1f),
                                isSpeechActive = active,
                                isSentinelStandby = false,
                            )
                        }
                    }
                } else {
                    if (now - currentChunkStartedAtMs >= CHUNK_DURATION_MS) {
                        finalizeCurrentChunk(autoSync = true)
                        startNextChunk(markSpeechAtStart = false)
                        refreshCounts("60초 청크 처리 완료")
                    }
                    if (isScreenInteractive) {
                        updateSnapshot {
                            copy(
                                elapsedMs = now - sessionStartedAtMs,
                                amplitudeLevel = (rawAmp / 32767f).coerceIn(0f, 1f),
                                isSpeechActive = rawAmp > 0,
                                isSentinelStandby = false,
                            )
                        }
                    }
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun sniffSentinelWindow(nowMs: Long): Boolean {
        val sampleRate = 8_000
        val windowSamples = 2_800 // 350 ms @ 8 kHz
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        ).coerceAtLeast(windowSamples * 2)

        val record = sentinelAudioRecord ?: try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuf,
            ).also { sentinelAudioRecord = it }
        } catch (_: Exception) {
            return false
        }

        if (record.state != AudioRecord.STATE_INITIALIZED) {
            releaseSentinelSafely()
            return false
        }

        return try {
            record.startRecording()
            val pcm = ShortArray(windowSamples)
            var readTotal = 0
            while (readTotal < windowSamples) {
                val n = record.read(pcm, readTotal, windowSamples - readTotal)
                if (n <= 0) break
                readTotal += n
            }
            vadDetector.analyzePcm16Mono(pcm, readTotal, nowMs)
        } catch (_: Exception) {
            false
        } finally {
            // Release AudioRecord between sleep intervals so the Wear OS audio HAL/DSP can suspend.
            releaseSentinelSafely()
        }
    }

    private fun toggleMute() {
        if (!_snapshot.value.isRecording) return
        isMuted = !isMuted
        updateHibernateSignal()
        if (isMuted) {
            finalizeCurrentChunk(autoSync = false)
            releaseSentinelSafely()
            updateSnapshot {
                copy(
                    isMuted = true,
                    amplitudeLevel = 0f,
                    isSpeechActive = false,
                    isSentinelStandby = false,
                    lastStatusMessage = "음소거됨",
                )
            }
        } else {
            if (currentMode != VoiceCaptureMode.VAD) {
                startNextChunk(markSpeechAtStart = false)
            } else {
                updateSnapshot { copy(isSentinelStandby = true) }
            }
            updateSnapshot { copy(isMuted = false, lastStatusMessage = "수집 재개") }
        }
        notifySurfaces()
    }

    private fun revokeRecent(forceRevoke: Boolean) {
        if (_snapshot.value.isRecording) {
            releaseRecorderSafely()
            releaseSentinelSafely()
            currentRawFile?.let { WatchCryptoManager.zeroWipeFile(it) }
            currentRawFile = null
        }
        val summary = repository.revokeRecent(forceRevoke = forceRevoke)
        lifecycleScope.launch(Dispatchers.IO) {
            dataLayerSync.sendRevokeRecent(
                cutoffUtcMs = System.currentTimeMillis() - DeletionPolicyEngine.RECENT_REVOKE_WINDOW_MS,
                epoch = System.currentTimeMillis(),
                forceRevoke = forceRevoke,
                chunkIds = summary.affectedChunkIds,
            )
        }
        val msg = when {
            summary.blockedCount > 0 && !forceRevoke ->
                "전사 전 가드 차단(${summary.blockedCount}건) — 강제 삭제 필요"
            summary.wipedCount > 0 ->
                "최근 5분 ${summary.wipedCount}건 즉시 파기"
            else -> "삭제할 최근 청크 없음"
        }
        refreshCounts(msg)
        notifySurfaces()
    }

    private fun triggerSyncNow() {
        lifecycleScope.launch(Dispatchers.IO) {
            val initialTotal = repository.getUnsentCount()
            updateSnapshot {
                copy(
                    isSyncing = true,
                    syncSentCount = 0,
                    syncTotalCount = initialTotal,
                    syncRemainingCount = initialTotal,
                    currentSyncChunkId = null,
                    lastStatusMessage = "폰으로 세션 전송 중...",
                )
            }
            if (_snapshot.value.isRecording && !isMuted && mediaRecorder != null) {
                finalizeCurrentChunk(autoSync = false)
                if (currentMode != VoiceCaptureMode.VAD) {
                    startNextChunk(markSpeechAtStart = false)
                }
            }
            val report = dataLayerSync.syncPendingChunksWithReport { progress ->
                updateSnapshot {
                    copy(
                        isSyncing = progress.isSyncing,
                        syncSentCount = progress.sentCount,
                        syncTotalCount = progress.totalCount,
                        syncRemainingCount = progress.remainingCount,
                        currentSyncChunkId = progress.currentChunkId,
                    )
                }
            }
            lastAutoSyncAttemptMs = System.currentTimeMillis()
            refreshCounts(report.messageKo)
            updateSnapshot {
                copy(
                    isSyncing = false,
                    syncSentCount = 0,
                    syncTotalCount = 0,
                    syncRemainingCount = 0,
                    currentSyncChunkId = null,
                )
            }
            if (!_snapshot.value.isRecording) {
                stopSelf()
            }
        }
    }

    private fun stopAndSendNow() {
        val wasVad = currentMode == VoiceCaptureMode.VAD
        workerJob?.cancel()
        hibernateState.value = false
        releaseSentinelSafely()
        finalizeCurrentChunk(autoSync = false)
        val initialTotal = repository.getUnsentCount()
        updateSnapshot {
            copy(
                isRecording = false,
                isMuted = false,
                amplitudeLevel = 0f,
                isSpeechActive = false,
                isSentinelStandby = false,
                isOffBodyPaused = false,
                skippedSilentCount = maxOf(skippedSilentCount, pendingSkippedSilentCount),
                isSyncing = true,
                syncSentCount = 0,
                syncTotalCount = initialTotal,
                syncRemainingCount = initialTotal,
                currentSyncChunkId = null,
                lastStatusMessage = "저장 완료 · 폰으로 전송 중...",
            )
        }
        notifySurfaces()
        if (wasVad) {
            emitVadState(WatchDataLayerSync.Companion.WatchVadState.STOPPED_USER)
        }
        lifecycleScope.launch(Dispatchers.IO) {
            val report = dataLayerSync.syncPendingChunksWithReport { progress ->
                updateSnapshot {
                    copy(
                        isSyncing = progress.isSyncing,
                        syncSentCount = progress.sentCount,
                        syncTotalCount = progress.totalCount,
                        syncRemainingCount = progress.remainingCount,
                        currentSyncChunkId = progress.currentChunkId,
                    )
                }
            }
            refreshCounts(report.messageKo)
            updateSnapshot {
                copy(
                    isSyncing = false,
                    syncSentCount = 0,
                    syncTotalCount = 0,
                    syncRemainingCount = 0,
                    currentSyncChunkId = null,
                )
            }
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    private fun stopAndFinalize(
        statusMessage: String,
        vadStopState: String = WatchDataLayerSync.Companion.WatchVadState.STOPPED_USER,
    ) {
        val wasVad = currentMode == VoiceCaptureMode.VAD
        workerJob?.cancel()
        hibernateState.value = false
        releaseSentinelSafely()
        finalizeCurrentChunk(autoSync = false)
        updateSnapshot {
            copy(
                isRecording = false,
                isMuted = false,
                amplitudeLevel = 0f,
                isSpeechActive = false,
                isSentinelStandby = false,
                isOffBodyPaused = false,
                skippedSilentCount = maxOf(skippedSilentCount, pendingSkippedSilentCount),
            )
        }
        refreshCounts(statusMessage)
        notifySurfaces()
        if (wasVad) {
            emitVadState(vadStopState)
        }
        lifecycleScope.launch(Dispatchers.IO) {
            dataLayerSync.syncPendingChunks()
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun releaseSentinelSafely() {
        try {
            sentinelAudioRecord?.stop()
        } catch (_: Exception) {
        }
        try {
            sentinelAudioRecord?.release()
        } catch (_: Exception) {
        }
        sentinelAudioRecord = null
    }

    private fun releaseRecorderSafely() {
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

    private fun refreshCounts(statusMessage: String) {
        val list = repository.chunksFlow.value
        val unsent = repository.getUnsentCount()
        val onPhone = repository.getOnPhoneCount()
        updateSnapshot {
            copy(
                todayCount = repository.getTodayCount(),
                pendingCount = unsent,
                unsentCount = unsent,
                onPhoneCount = onPhone,
                pendingBytes = repository.getPendingBytes(),
                ackLeaseCount = onPhone,
                transcribedCount = list.count { it.transcribedAtUtcMs != null && it.integrityVerified },
                phoneReachable = WatchDataLayerSync.phoneReachableFlow.value,
                lastStatusMessage = statusMessage,
            )
        }
    }

    private fun readBatteryPercent(): Int {
        val bm = getSystemService(BATTERY_SERVICE) as? BatteryManager ?: return 100
        return bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY).takeIf { it in 0..100 } ?: 100
    }

    private fun notifySurfaces() {
        TdayStatusComplicationService.requestUpdate(applicationContext)
        TdayRecordTileService.requestUpdate(applicationContext)
    }

    private fun createNotificationChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.notif_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = getString(R.string.notif_channel_desc)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(contentText: String): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, WearMainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stopIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, WearAudioRecorderService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle(getString(R.string.app_name))
            .setContentText(contentText)
            .setOngoing(true)
            .setContentIntent(openIntent)
            .addAction(0, "저장 후 종료", stopIntent)
            .build()
    }

    companion object {
        private const val TAG = "WearAudioRecorder"
        const val ACTION_START = "com.byhadong.tday.wear.action.START"
        const val ACTION_TOGGLE_VAD = "com.byhadong.tday.wear.action.TOGGLE_VAD"
        const val ACTION_SET_VAD_PROFILE = "com.byhadong.tday.wear.action.SET_VAD_PROFILE"
        const val ACTION_STOP = "com.byhadong.tday.wear.action.STOP"
        const val ACTION_STOP_AND_SEND = "com.byhadong.tday.wear.action.STOP_AND_SEND"
        const val ACTION_TOGGLE_MUTE = "com.byhadong.tday.wear.action.TOGGLE_MUTE"
        const val ACTION_REVOKE_RECENT = "com.byhadong.tday.wear.action.REVOKE_RECENT"
        const val ACTION_SYNC_NOW = "com.byhadong.tday.wear.action.SYNC_NOW"
        const val EXTRA_MODE = "mode"
        const val EXTRA_VAD_PROFILE = "vad_profile"
        const val EXTRA_FORCE_REVOKE = "force_revoke"

        private const val CHANNEL_ID = "tday_wear_rec"
        private const val NOTIFICATION_ID = 42819
        private const val CHUNK_DURATION_MS = 60_000L
        private const val DEEP_ECO_AFTER_MS = 120_000L
        private const val BATCH_SYNC_INTERVAL_MS = 15L * 60_000L
        private const val BATCH_SYNC_THRESHOLD_CHUNKS = 8

        private val _snapshot = MutableStateFlow(RecorderSnapshot())
        val snapshot: StateFlow<RecorderSnapshot> = _snapshot.asStateFlow()

        private fun updateSnapshot(transform: RecorderSnapshot.() -> RecorderSnapshot) {
            _snapshot.value = _snapshot.value.transform()
        }

        fun startFromUserTap(context: Context, mode: VoiceCaptureMode = VoiceCaptureMode.VAD) {
            val intent = Intent(context, WearAudioRecorderService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_MODE, mode.wireName)
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun toggleVadFromUserTap(context: Context) {
            val intent = Intent(context, WearAudioRecorderService::class.java).apply {
                action = ACTION_TOGGLE_VAD
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun setVadProfile(context: Context, profile: VadPowerProfile) {
            val intent = Intent(context, WearAudioRecorderService::class.java).apply {
                action = ACTION_SET_VAD_PROFILE
                putExtra(EXTRA_VAD_PROFILE, profile.wireName)
            }
            context.startService(intent)
        }

        fun sendAction(context: Context, action: String, forceRevoke: Boolean = false) {
            val intent = Intent(context, WearAudioRecorderService::class.java).apply {
                this.action = action
                putExtra(EXTRA_FORCE_REVOKE, forceRevoke)
            }
            context.startService(intent)
        }

        fun notifyExternalRepoUpdate(context: Context, statusMessage: String) {
            val repo = ChunkRepository.getInstance(context.applicationContext)
            val list = repo.chunksFlow.value
            val unsent = repo.getUnsentCount()
            val onPhone = repo.getOnPhoneCount()
            updateSnapshot {
                copy(
                    todayCount = repo.getTodayCount(),
                    pendingCount = unsent,
                    unsentCount = unsent,
                    onPhoneCount = onPhone,
                    pendingBytes = repo.getPendingBytes(),
                    ackLeaseCount = onPhone,
                    transcribedCount = list.count { it.transcribedAtUtcMs != null && it.integrityVerified },
                    phoneReachable = WatchDataLayerSync.phoneReachableFlow.value,
                    lastStatusMessage = statusMessage,
                )
            }
        }
    }
}
