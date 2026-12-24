package com.byhadong.tday.wear.audio

import android.Manifest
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
import android.media.MediaRecorder
import android.os.BatteryManager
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
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID

/**
 * Android 14+ compliant foregroundServiceType="microphone" service.
 * Started ONLY from an explicit user tap (Tile, Complication, or WearMainActivity).
 * Defaults to VoiceCaptureMode.VAD (250ms energy + 4000ms hangover): zero-wipes silent chunks,
 * seals speech chunks immediately via AndroidKeyStore AES/GCM/NoPadding, enforces 256 MB cap,
 * stops at <= 25% battery, and auto-flushes via WatchDataLayerSync.
 */
class WearAudioRecorderService : LifecycleService() {

    private lateinit var repository: ChunkRepository
    private lateinit var dataLayerSync: WatchDataLayerSync
    private val vadDetector = VadSpeechDetector()

    private var mediaRecorder: MediaRecorder? = null
    private var currentRawFile: File? = null
    private var currentSessionId: String = ""
    private var currentChunkSeq: Int = 0
    private var currentChunkStartedAtMs: Long = 0L
    private var sessionStartedAtMs: Long = 0L
    private var currentMode: VoiceCaptureMode = VoiceCaptureMode.VAD
    private var isMuted: Boolean = false
    private var tickerJob: Job? = null

    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: return
            val scale = (intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)).coerceAtLeast(1)
            val pct = (level * 100) / scale
            updateSnapshot { copy(batteryPercent = pct) }
            if (_snapshot.value.isRecording && DeletionPolicyEngine.shouldStopForBattery(pct)) {
                stopAndFinalize("배터리 ${pct}% 이하로 안전 종료됨")
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        repository = ChunkRepository.getInstance(applicationContext)
        dataLayerSync = WatchDataLayerSync(applicationContext, repository)
        WatchDataLayerSync.ensureConnectivityAutoFlush(applicationContext)
        createNotificationChannel()
        registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        refreshCounts("대기 중")
    }

    override fun onDestroy() {
        unregisterReceiver(batteryReceiver)
        tickerJob?.cancel()
        releaseRecorderSafely()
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
        currentSessionId = UUID.randomUUID().toString()
        currentChunkSeq = 0
        sessionStartedAtMs = System.currentTimeMillis()
        vadDetector.resetForNextChunk()

        startForeground(
            NOTIFICATION_ID,
            buildNotification("녹음 중 (${mode.labelKo})"),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
        )

        Log.i(TAG, "Started FGS recording mode=${mode.wireName} session=$currentSessionId")
        startNextChunk()
        startTicker()
        updateSnapshot {
            copy(
                isRecording = true,
                isMuted = false,
                mode = mode,
                elapsedMs = 0L,
                isSpeechActive = false,
                batteryPercent = batteryPct,
                lastStatusMessage = "${mode.labelKo} 수집 시작",
            )
        }
        notifySurfaces()
    }

    private fun startNextChunk() {
        releaseRecorderSafely()
        if (!repository.canAcceptChunk()) {
            stopAndFinalize("256 MB 상한 도달로 종료")
            return
        }
        vadDetector.resetForNextChunk()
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
            recorder.setAudioEncodingBitRate(16_000)
            recorder.setOutputFile(rawFile.absolutePath)
            recorder.prepare()
            recorder.start()
            mediaRecorder = recorder
        } catch (e: Exception) {
            Log.e(TAG, "MediaRecorder init failed: ${e.javaClass.simpleName}")
            recorder.release()
            mediaRecorder = null
            stopAndFinalize("오디오 인코더 초기화 실패")
        }
    }

    private fun finalizeCurrentChunk() {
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
            lifecycleScope.launch(Dispatchers.IO) {
                dataLayerSync.syncPendingChunks()
            }
        }
    }

    private fun toggleMute() {
        if (!_snapshot.value.isRecording) return
        isMuted = !isMuted
        if (isMuted) {
            finalizeCurrentChunk()
            updateSnapshot {
                copy(
                    isMuted = true,
                    amplitudeLevel = 0f,
                    isSpeechActive = false,
                    lastStatusMessage = "음소거됨",
                )
            }
        } else {
            startNextChunk()
            updateSnapshot { copy(isMuted = false, lastStatusMessage = "녹음 재개") }
        }
        notifySurfaces()
    }

    private fun revokeRecent(forceRevoke: Boolean) {
        if (_snapshot.value.isRecording) {
            releaseRecorderSafely()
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
            updateSnapshot { copy(isSyncing = true, lastStatusMessage = "폰으로 세션 전송 중...") }
            if (_snapshot.value.isRecording && !isMuted) {
                finalizeCurrentChunk()
                startNextChunk()
            }
            val report = dataLayerSync.syncPendingChunksWithReport()
            refreshCounts(report.messageKo)
            updateSnapshot { copy(isSyncing = false) }
            if (!_snapshot.value.isRecording) {
                stopSelf()
            }
        }
    }

    private fun stopAndSendNow() {
        tickerJob?.cancel()
        finalizeCurrentChunk()
        updateSnapshot {
            copy(
                isRecording = false,
                isMuted = false,
                amplitudeLevel = 0f,
                isSpeechActive = false,
                isSyncing = true,
                lastStatusMessage = "저장 완료 · 폰으로 전송 중...",
            )
        }
        notifySurfaces()
        lifecycleScope.launch(Dispatchers.IO) {
            val report = dataLayerSync.syncPendingChunksWithReport()
            refreshCounts(report.messageKo)
            updateSnapshot { copy(isSyncing = false) }
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    private fun stopAndFinalize(statusMessage: String) {
        tickerJob?.cancel()
        finalizeCurrentChunk()
        updateSnapshot {
            copy(
                isRecording = false,
                isMuted = false,
                amplitudeLevel = 0f,
                isSpeechActive = false,
            )
        }
        refreshCounts(statusMessage)
        notifySurfaces()
        lifecycleScope.launch(Dispatchers.IO) {
            dataLayerSync.syncPendingChunks()
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startTicker() {
        tickerJob?.cancel()
        tickerJob = lifecycleScope.launch {
            while (_snapshot.value.isRecording) {
                delay(VadSpeechDetector.SAMPLE_INTERVAL_MS)
                val now = System.currentTimeMillis()
                if (!isMuted && now - currentChunkStartedAtMs >= CHUNK_DURATION_MS) {
                    finalizeCurrentChunk()
                    startNextChunk()
                    refreshCounts("60초 청크 처리 완료")
                }
                val rawAmp = if (isMuted) {
                    0
                } else {
                    try {
                        mediaRecorder?.maxAmplitude ?: 0
                    } catch (_: Exception) {
                        0
                    }
                }
                val speechActive = if (!isMuted && currentMode == VoiceCaptureMode.VAD) {
                    vadDetector.onAmplitudeSample(rawAmp, now)
                } else {
                    !isMuted && rawAmp > 0
                }
                updateSnapshot {
                    copy(
                        elapsedMs = now - sessionStartedAtMs,
                        amplitudeLevel = (rawAmp / 32767f).coerceIn(0f, 1f),
                        isSpeechActive = speechActive,
                    )
                }
            }
        }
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
        const val ACTION_STOP = "com.byhadong.tday.wear.action.STOP"
        const val ACTION_STOP_AND_SEND = "com.byhadong.tday.wear.action.STOP_AND_SEND"
        const val ACTION_TOGGLE_MUTE = "com.byhadong.tday.wear.action.TOGGLE_MUTE"
        const val ACTION_REVOKE_RECENT = "com.byhadong.tday.wear.action.REVOKE_RECENT"
        const val ACTION_SYNC_NOW = "com.byhadong.tday.wear.action.SYNC_NOW"
        const val EXTRA_MODE = "mode"
        const val EXTRA_FORCE_REVOKE = "force_revoke"

        private const val CHANNEL_ID = "tday_wear_rec"
        private const val NOTIFICATION_ID = 42819
        private const val CHUNK_DURATION_MS = 60_000L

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
