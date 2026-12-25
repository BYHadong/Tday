package com.byhadong.tday.wear.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.material.Chip
import androidx.wear.compose.material.ChipDefaults
import androidx.wear.compose.material.CircularProgressIndicator
import androidx.wear.compose.material.MaterialTheme
import androidx.wear.compose.material.PositionIndicator
import androidx.wear.compose.material.Scaffold
import androidx.wear.compose.material.Text
import androidx.wear.compose.material.TimeText
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import com.byhadong.tday.wear.audio.WearAudioRecorderService
import com.byhadong.tday.wear.data.ChunkRepository
import com.byhadong.tday.wear.model.RecorderSnapshot
import com.byhadong.tday.wear.model.VadPowerProfile
import com.byhadong.tday.wear.model.VoiceCaptureMode
import com.byhadong.tday.wear.policy.DeletionPolicyEngine
import com.byhadong.tday.wear.sync.WatchDataLayerSync
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

private enum class WearTab { RECORD_W02, SYNC_W04 }

/**
 * Hosts W-02 Recording Control Screen and W-04 Sync Queue & Storage Screen.
 */
class WearMainActivity : ComponentActivity() {

    private var pendingToggleOnPermission = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WatchDataLayerSync.ensureConnectivityAutoFlush(applicationContext)
        handleLaunchIntent(intent)

        setContent {
            MaterialTheme {
                TdayWearApp(
                    initialPendingToggle = pendingToggleOnPermission,
                    onConsumedPendingToggle = { pendingToggleOnPermission = false },
                )
            }
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleLaunchIntent(intent)
    }

    private fun handleLaunchIntent(launchIntent: android.content.Intent?) {
        val toggleVad = launchIntent?.getBooleanExtra(EXTRA_TOGGLE_VAD, false) == true
        val legacyAutoStart = launchIntent?.getBooleanExtra(EXTRA_AUTO_START_ONETAP, false) == true
        if (!toggleVad && !legacyAutoStart) return

        val hasMic = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        if (hasMic) {
            if (toggleVad) {
                WearAudioRecorderService.toggleVadFromUserTap(this)
            } else if (!WearAudioRecorderService.snapshot.value.isRecording) {
                WearAudioRecorderService.startFromUserTap(this, VoiceCaptureMode.VAD)
            }
        } else {
            pendingToggleOnPermission = true
        }
    }

    companion object {
        const val EXTRA_TOGGLE_VAD = "toggle_vad"
        const val EXTRA_AUTO_START_ONETAP = "auto_start_onetap"
    }
}

@Composable
private fun TdayWearApp(
    initialPendingToggle: Boolean = false,
    onConsumedPendingToggle: () -> Unit = {},
) {
    val context = LocalContext.current
    val snapshot by WearAudioRecorderService.snapshot.collectAsState()
    val repository = remember { ChunkRepository.getInstance(context) }
    val chunks by repository.chunksFlow.collectAsState()
    val listState = rememberScalingLazyListState()
    var activeTab by remember { mutableStateOf(WearTab.RECORD_W02) }
    var selectedMode by remember { mutableStateOf(VoiceCaptureMode.VAD) }
    var confirmForceRevoke by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions(),
    ) { grants ->
        if (grants[Manifest.permission.RECORD_AUDIO] == true) {
            WearAudioRecorderService.startFromUserTap(context, selectedMode)
        }
    }

    androidx.compose.runtime.LaunchedEffect(initialPendingToggle) {
        if (initialPendingToggle) {
            onConsumedPendingToggle()
            permissionLauncher.launch(
                arrayOf(
                    Manifest.permission.RECORD_AUDIO,
                    Manifest.permission.POST_NOTIFICATIONS,
                ),
            )
        }
    }

    Scaffold(
        timeText = { TimeText() },
        positionIndicator = {
            if (!snapshot.isSyncing) {
                PositionIndicator(scalingLazyListState = listState)
            }
        },
    ) {
        if (snapshot.isSyncing) {
            SyncTransferProgressScreen(snapshot)
            return@Scaffold
        }

        ScalingLazyColumn(
            state = listState,
            modifier = Modifier
                .fillMaxSize()
                .background(Color(0xFF0B1120)),
            verticalArrangement = Arrangement.spacedBy(6.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            item {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.padding(top = 4.dp),
                ) {
                    TabPill("W-02 녹음", activeTab == WearTab.RECORD_W02) {
                        activeTab = WearTab.RECORD_W02
                    }
                    TabPill("W-04 큐", activeTab == WearTab.SYNC_W04) {
                        activeTab = WearTab.SYNC_W04
                    }
                }
            }

            if (activeTab == WearTab.RECORD_W02) {
                item {
                    StatusHeaderCard(snapshot)
                }

                if (!snapshot.isRecording) {
                    item {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                            modifier = Modifier.fillMaxWidth(0.92f),
                        ) {
                            VoiceCaptureMode.entries.forEach { mode ->
                                ModePill(
                                    label = mode.labelKo,
                                    selected = selectedMode == mode,
                                    modifier = Modifier.weight(1f),
                                ) {
                                    selectedMode = mode
                                }
                            }
                        }
                    }
                    if (selectedMode == VoiceCaptureMode.VAD) {
                        item {
                            VadProfileChipRow(
                                selectedProfile = snapshot.vadProfile,
                                onSelect = { profile ->
                                    WearAudioRecorderService.setVadProfile(context, profile)
                                },
                            )
                        }
                    }
                    item {
                        Chip(
                            onClick = {
                                val hasMic = ContextCompat.checkSelfPermission(
                                    context,
                                    Manifest.permission.RECORD_AUDIO,
                                ) == PackageManager.PERMISSION_GRANTED
                                if (hasMic) {
                                    WearAudioRecorderService.startFromUserTap(context, selectedMode)
                                } else {
                                    permissionLauncher.launch(
                                        arrayOf(
                                            Manifest.permission.RECORD_AUDIO,
                                            Manifest.permission.POST_NOTIFICATIONS,
                                        ),
                                    )
                                }
                            },
                            label = {
                                Text(
                                    if (selectedMode == VoiceCaptureMode.VAD) "VAD 수집 켜기"
                                    else "녹음 시작 (${selectedMode.labelKo})",
                                )
                            },
                            colors = ChipDefaults.primaryChipColors(backgroundColor = Color(0xFF0284C7)),
                            modifier = Modifier.fillMaxWidth(0.9f),
                        )
                    }
                    if (repository.getUnsentCount() > 0 || snapshot.unsentCount > 0) {
                        val unsent = maxOf(repository.getUnsentCount(), snapshot.unsentCount)
                        item {
                            Chip(
                                onClick = {
                                    if (!snapshot.isSyncing) {
                                        WearAudioRecorderService.sendAction(
                                            context,
                                            WearAudioRecorderService.ACTION_SYNC_NOW,
                                        )
                                    }
                                },
                                enabled = !snapshot.isSyncing,
                                label = {
                                    Text(
                                        if (snapshot.isSyncing) "폰으로 전송 중..."
                                        else "미전송 세션 보내기 (${unsent}건)",
                                    )
                                },
                                colors = ChipDefaults.primaryChipColors(backgroundColor = Color(0xFF0D9488)),
                                modifier = Modifier.fillMaxWidth(0.9f),
                            )
                        }
                    }
                } else {
                    if (selectedMode == VoiceCaptureMode.VAD) {
                        item {
                            VadProfileChipRow(
                                selectedProfile = snapshot.vadProfile,
                                onSelect = { profile ->
                                    WearAudioRecorderService.setVadProfile(context, profile)
                                },
                            )
                        }
                    }
                    item {
                        Chip(
                            onClick = {
                                WearAudioRecorderService.sendAction(
                                    context,
                                    WearAudioRecorderService.ACTION_STOP_AND_SEND,
                                )
                            },
                            label = { Text("저장 후 폰으로 보내기") },
                            colors = ChipDefaults.primaryChipColors(backgroundColor = Color(0xFF0D9488)),
                            modifier = Modifier.fillMaxWidth(0.9f),
                        )
                    }
                    item {
                        Chip(
                            onClick = {
                                WearAudioRecorderService.sendAction(
                                    context,
                                    WearAudioRecorderService.ACTION_STOP,
                                )
                            },
                            label = {
                                Text(
                                    if (snapshot.mode == VoiceCaptureMode.VAD) "VAD 수집 끄기"
                                    else "저장 후 종료",
                                )
                            },
                            colors = ChipDefaults.secondaryChipColors(backgroundColor = Color(0xFF991B1B)),
                            modifier = Modifier.fillMaxWidth(0.9f),
                        )
                    }
                    item {
                        Chip(
                            onClick = {
                                WearAudioRecorderService.sendAction(
                                    context,
                                    WearAudioRecorderService.ACTION_TOGGLE_MUTE,
                                )
                            },
                            label = { Text(if (snapshot.isMuted) "음소거 해제" else "Mute (일시정지)") },
                            colors = ChipDefaults.secondaryChipColors(
                                backgroundColor = if (snapshot.isMuted) Color(0xFFD97706) else Color(0xFF334155),
                            ),
                            modifier = Modifier.fillMaxWidth(0.9f),
                        )
                    }
                }

                item {
                    if (!confirmForceRevoke) {
                        Chip(
                            onClick = { confirmForceRevoke = true },
                            label = { Text("최근 5분 삭제") },
                            colors = ChipDefaults.secondaryChipColors(backgroundColor = Color(0xFF7F1D1D)),
                            modifier = Modifier.fillMaxWidth(0.9f),
                        )
                    } else {
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text(
                                text = "미전사 청크 즉시 파기(forceRevoke)?",
                                fontSize = 11.sp,
                                color = Color(0xFFFCA5A5),
                                textAlign = TextAlign.Center,
                            )
                            Chip(
                                onClick = {
                                    confirmForceRevoke = false
                                    WearAudioRecorderService.sendAction(
                                        context,
                                        WearAudioRecorderService.ACTION_REVOKE_RECENT,
                                        forceRevoke = true,
                                    )
                                },
                                label = { Text("예, 즉시 파기") },
                                colors = ChipDefaults.primaryChipColors(backgroundColor = Color(0xFFDC2626)),
                                modifier = Modifier.fillMaxWidth(0.9f),
                            )
                            Chip(
                                onClick = { confirmForceRevoke = false },
                                label = { Text("취소") },
                                colors = ChipDefaults.secondaryChipColors(),
                                modifier = Modifier.fillMaxWidth(0.9f),
                            )
                        }
                    }
                }
            } else {
                // W-04 Sync Queue & Storage Screen
                val pendingList = chunks.filter { !it.tombstoned }
                val pendingBytes = pendingList.sumOf { it.byteSize }
                val usedMb = pendingBytes / (1024f * 1024f)
                val maxMb = DeletionPolicyEngine.MAX_PENDING_QUEUE_BYTES / (1024f * 1024f)
                val ratio = (usedMb / maxMb).coerceIn(0f, 1f)
                val unsentCount = repository.getUnsentCount()
                val onPhoneCount = repository.getOnPhoneCount()
                val transcribedCount = pendingList.count { it.transcribedAtUtcMs != null && it.integrityVerified }

                item {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier
                            .fillMaxWidth(0.9f)
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0xFF1E293B))
                            .padding(10.dp),
                    ) {
                        Text(
                            text = "미전송 ${unsentCount}건 · 폰 전달됨 ${onPhoneCount}건",
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White,
                        )
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = String.format("%.2f / %.0f MB", usedMb, maxMb),
                            fontSize = 11.sp,
                            color = Color(0xFF38BDF8),
                        )
                        Spacer(modifier = Modifier.height(4.dp))
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(6.dp)
                                .clip(RoundedCornerShape(3.dp))
                                .background(Color(0xFF334155)),
                        ) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth(ratio)
                                    .height(6.dp)
                                    .background(if (ratio > 0.85f) Color(0xFFEF4444) else Color(0xFF38BDF8)),
                            )
                        }
                        Spacer(modifier = Modifier.height(6.dp))
                        Text(
                            text = "전사완료 ${transcribedCount}건 · 오늘 ${repository.getTodayCount()}건",
                            fontSize = 10.sp,
                            color = Color(0xFFCBD5E1),
                        )
                    }
                }
                item {
                    Chip(
                        onClick = {
                            if (!snapshot.isSyncing) {
                                WearAudioRecorderService.sendAction(
                                    context,
                                    WearAudioRecorderService.ACTION_SYNC_NOW,
                                )
                            }
                        },
                        enabled = !snapshot.isSyncing,
                        label = {
                            Text(
                                if (snapshot.isSyncing) "폰으로 전송 중..."
                                else "세션 지금 폰으로 보내기",
                            )
                        },
                        colors = ChipDefaults.primaryChipColors(backgroundColor = Color(0xFF0284C7)),
                        modifier = Modifier.fillMaxWidth(0.9f),
                    )
                }
            }

            snapshot.lastStatusMessage?.let { msg ->
                item {
                    Text(
                        text = msg,
                        fontSize = 10.sp,
                        color = Color(0xFF94A3B8),
                        textAlign = TextAlign.Center,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun StatusHeaderCard(snapshot: RecorderSnapshot) {
    val secs = (snapshot.elapsedMs / 1000L).coerceAtLeast(0L)
    val mm = secs / 60L
    val ss = secs % 60L
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier
            .fillMaxWidth(0.9f)
            .clip(RoundedCornerShape(14.dp))
            .background(Color(0xFF1E293B))
            .padding(8.dp),
    ) {
        Text(
            text = String.format("%02d:%02d", mm, ss),
            fontSize = 22.sp,
            fontWeight = FontWeight.Bold,
            color = if (snapshot.isRecording) Color(0xFF38BDF8) else Color.White,
        )
        Text(
            text = "${snapshot.complicationStatus.shortLabel} · ${snapshot.mode.labelKo} · BAT ${snapshot.batteryPercent}%",
            fontSize = 10.sp,
            color = Color(0xFFCBD5E1),
        )
        val powerSublabel = when {
            snapshot.isOffBodyPaused -> "손목 탈착·충전 자동절전 (0mW)"
            snapshot.isRecording && snapshot.isSentinelStandby -> "${snapshot.vadProfile.labelKo} 감시 중 (인코더 OFF)"
            snapshot.isRecording -> "음성 포착 녹음 중 (12kbps)"
            else -> null
        }
        if (powerSublabel != null) {
            Text(
                text = powerSublabel,
                fontSize = 9.sp,
                color = if (snapshot.isSentinelStandby || snapshot.isOffBodyPaused) Color(0xFF34D399) else Color(0xFF38BDF8),
            )
        }
        if (snapshot.skippedSilentCount > 0 || snapshot.isSpeechActive) {
            Text(
                text = if (snapshot.isSpeechActive) "음성 감지됨 · 무음 스킵 ${snapshot.skippedSilentCount}"
                else "무음 스킵 ${snapshot.skippedSilentCount}건",
                fontSize = 9.sp,
                color = if (snapshot.isSpeechActive) Color(0xFF34D399) else Color(0xFF94A3B8),
            )
        }
        Spacer(modifier = Modifier.height(4.dp))
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(4.dp)
                .clip(RoundedCornerShape(2.dp))
                .background(Color(0xFF334155)),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth(snapshot.amplitudeLevel.coerceIn(0.04f, 1f))
                    .height(4.dp)
                    .background(if (snapshot.isMuted) Color(0xFFF59E0B) else Color(0xFF22D3EE)),
            )
        }
    }
}

@Composable
private fun TabPill(label: String, selected: Boolean, onClick: () -> Unit) {
    Chip(
        onClick = onClick,
        label = { Text(label, fontSize = 10.sp) },
        colors = if (selected) {
            ChipDefaults.primaryChipColors(backgroundColor = Color(0xFF0284C7))
        } else {
            ChipDefaults.secondaryChipColors(backgroundColor = Color(0xFF1E293B))
        },
        modifier = Modifier.height(28.dp),
    )
}

@Composable
private fun SyncTransferProgressScreen(snapshot: RecorderSnapshot) {
    val total = snapshot.syncTotalCount.coerceAtLeast(0)
    val sent = snapshot.syncSentCount.coerceIn(0, total)
    val remaining = snapshot.syncRemainingCount.coerceAtLeast(0)
    val progress = snapshot.syncProgressFraction
    val percent = (progress * 100f).toInt()

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0B1120)),
        contentAlignment = Alignment.Center,
    ) {
        if (total > 0) {
            CircularProgressIndicator(
                progress = progress,
                modifier = Modifier
                    .fillMaxSize()
                    .padding(6.dp),
                indicatorColor = Color(0xFF38BDF8),
                trackColor = Color(0xFF1E293B),
                strokeWidth = 6.dp,
            )
        } else {
            CircularProgressIndicator(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(6.dp),
                indicatorColor = Color(0xFF38BDF8),
                trackColor = Color(0xFF1E293B),
                strokeWidth = 6.dp,
            )
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.padding(horizontal = 24.dp),
        ) {
            Text(
                text = "폰으로 전송 중",
                fontSize = 11.sp,
                color = Color(0xFF94A3B8),
                textAlign = TextAlign.Center,
            )
            Text(
                text = if (total > 0) "${percent}%" else "준비 중",
                fontSize = 24.sp,
                fontWeight = FontWeight.Bold,
                color = Color(0xFF38BDF8),
                textAlign = TextAlign.Center,
            )
            Text(
                text = "보낸 파일 $sent / 전체 $total",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = Color.White,
                textAlign = TextAlign.Center,
            )
            Text(
                text = "남은 ${remaining}개",
                fontSize = 11.sp,
                color = Color(0xFF34D399),
                textAlign = TextAlign.Center,
            )
        }
    }
}

@Composable
private fun VadProfileChipRow(
    selectedProfile: VadPowerProfile,
    onSelect: (VadPowerProfile) -> Unit,
) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier.fillMaxWidth(0.92f),
    ) {
        VadPowerProfile.entries.forEach { profile ->
            ModePill(
                label = "${profile.labelKo} VAD",
                selected = selectedProfile == profile,
                modifier = Modifier.weight(1f),
            ) {
                onSelect(profile)
            }
        }
    }
}

@Composable
private fun ModePill(
    label: String,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Chip(
        onClick = onClick,
        label = { Text(label, fontSize = 10.sp, textAlign = TextAlign.Center) },
        colors = if (selected) {
            ChipDefaults.primaryChipColors(backgroundColor = Color(0xFF0EA5E9))
        } else {
            ChipDefaults.secondaryChipColors(backgroundColor = Color(0xFF1E293B))
        },
        modifier = modifier.height(30.dp),
    )
}
