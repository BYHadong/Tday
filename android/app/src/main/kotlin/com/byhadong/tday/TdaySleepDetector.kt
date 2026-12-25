package com.byhadong.tday

import android.Manifest
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.content.ContextCompat
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import com.google.android.gms.location.ActivityRecognition
import com.google.android.gms.location.SleepSegmentEvent
import com.google.android.gms.location.SleepSegmentRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Privacy-first 3-tier sleep detector for Android:
 *  - Tier 1: Health Connect `SleepSessionRecord` (`READ_SLEEP`)
 *  - Tier 2: Play Services Activity Recognition `SleepSegmentEvent`
 *  - Tier 3: Overnight screen-off + charging inactivity heuristic
 *
 * All persisted state is encrypted via AndroidKeyStore AES-256-GCM with 14-day retention.
 */
object TdaySleepDetector {
    private const val PREFS_NAME = "tday_sleep_vault"
    private const val KEY_SEGMENTS = "sleep_segments_enc"
    private const val KEY_SCREEN_EVENTS = "screen_events_enc"
    private const val KEY_SLEEP_API_REGISTERED = "sleep_api_registered"
    private const val KEY_ALIAS = "tday_sleep_aes256"
    private const val ANDROID_KEYSTORE = "AndroidKeyStore"
    private const val AES_GCM = "AES/GCM/NoPadding"
    private const val GCM_IV_LEN = 12
    private const val RETENTION_MS = 14L * 24L * 60L * 60L * 1000L
    private const val MIN_HEURISTIC_DURATION_MS = 3L * 60L * 60L * 1000L
    private const val SLEEP_SEGMENT_REQ_CODE = 4401

    private var screenReceiver: BroadcastReceiver? = null

    fun hasActivityRecognitionPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACTIVITY_RECOGNITION
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun isHealthConnectAvailable(context: Context): Boolean {
        return try {
            val status = HealthConnectClient.getSdkStatus(context)
            status == HealthConnectClient.SDK_AVAILABLE
        } catch (_: Exception) {
            false
        }
    }

    fun registerScreenStateObserver(context: Context) {
        if (screenReceiver != null) return
        val appCtx = context.applicationContext
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                val eventType = when (intent.action) {
                    Intent.ACTION_SCREEN_OFF -> "SCREEN_OFF"
                    Intent.ACTION_SCREEN_ON -> "SCREEN_ON"
                    Intent.ACTION_USER_PRESENT -> "USER_PRESENT"
                    Intent.ACTION_POWER_CONNECTED -> "POWER_ON"
                    Intent.ACTION_POWER_DISCONNECTED -> "POWER_OFF"
                    else -> return
                }
                val pm = ctx.getSystemService(Context.POWER_SERVICE) as? PowerManager
                val interactive = pm?.isInteractive ?: (eventType != "SCREEN_OFF")
                recordScreenEvent(appCtx, System.currentTimeMillis(), eventType, interactive)
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_POWER_CONNECTED)
            addAction(Intent.ACTION_POWER_DISCONNECTED)
        }
        try {
            ContextCompat.registerReceiver(
                appCtx,
                receiver,
                filter,
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
            screenReceiver = receiver
        } catch (_: Exception) {
            // Safe fallback if registration is unavailable.
        }
    }

    fun unregisterScreenStateObserver(context: Context) {
        val receiver = screenReceiver ?: return
        screenReceiver = null
        try {
            context.applicationContext.unregisterReceiver(receiver)
        } catch (_: Exception) {
        }
    }

    suspend fun getSleepPermissionStatus(context: Context): Map<String, Any> =
        withContext(Dispatchers.IO) {
            val hcAvailable = isHealthConnectAvailable(context)
            val hcGranted = if (hcAvailable) {
                try {
                    val client = HealthConnectClient.getOrCreate(context)
                    val granted = client.permissionController.getGrantedPermissions()
                    granted.contains(
                        HealthPermission.getReadPermission(SleepSessionRecord::class)
                    )
                } catch (_: SecurityException) {
                    false
                } catch (_: Exception) {
                    false
                }
            } else {
                false
            }
            val arGranted = hasActivityRecognitionPermission(context)
            val registered = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getBoolean(KEY_SLEEP_API_REGISTERED, false)
            mapOf(
                "healthConnectAvailable" to hcAvailable,
                "healthConnectReadSleepGranted" to hcGranted,
                "activityRecognitionGranted" to arGranted,
                "sleepApiRegistered" to registered,
            )
        }

    fun registerSleepApiUpdates(context: Context): Boolean {
        if (!hasActivityRecognitionPermission(context)) return false
        return try {
            val pi = createSleepPendingIntent(context)
            ActivityRecognition.getClient(context)
                .requestSleepSegmentUpdates(pi, SleepSegmentRequest.getDefaultSleepSegmentRequest())
                .addOnSuccessListener {
                    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit().putBoolean(KEY_SLEEP_API_REGISTERED, true).apply()
                }
                .addOnFailureListener {
                    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit().putBoolean(KEY_SLEEP_API_REGISTERED, false).apply()
                }
            true
        } catch (_: SecurityException) {
            false
        } catch (_: Exception) {
            false
        }
    }

    fun unregisterSleepApiUpdates(context: Context): Boolean {
        return try {
            val pi = createSleepPendingIntent(context)
            ActivityRecognition.getClient(context).removeSleepSegmentUpdates(pi)
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_SLEEP_API_REGISTERED, false).apply()
            true
        } catch (_: SecurityException) {
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun createSleepPendingIntent(context: Context): PendingIntent {
        val intent = Intent().apply {
            component = ComponentName(context, TdaySleepSegmentReceiver::class.java)
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getBroadcast(context, SLEEP_SEGMENT_REQ_CODE, intent, flags)
    }

    fun persistSleepSegments(context: Context, events: List<SleepSegmentEvent>) {
        if (events.isEmpty()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val cutoff = System.currentTimeMillis() - RETENTION_MS
        val arr = readEncryptedArray(prefs.getString(KEY_SEGMENTS, null))
        val existingIds = mutableSetOf<String>()
        val kept = JSONArray()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val endMs = obj.optLong("endMs", 0L)
            if (endMs >= cutoff) {
                kept.put(obj)
                existingIds.add(obj.optString("id"))
            }
        }
        for (seg in events) {
            if (seg.status == SleepSegmentEvent.STATUS_NOT_DETECTED) continue
            val startMs = seg.startTimeMillis
            val endMs = seg.endTimeMillis
            if (endMs <= startMs) continue
            val id = "sleep_api_${startMs}_$endMs"
            if (existingIds.contains(id)) continue
            existingIds.add(id)
            kept.put(
                JSONObject()
                    .put("id", id)
                    .put("startMs", startMs)
                    .put("endMs", endMs)
            )
        }
        prefs.edit().putString(KEY_SEGMENTS, encryptString(kept.toString())).apply()
    }

    @Synchronized
    private fun recordScreenEvent(
        context: Context,
        timestampMs: Long,
        type: String,
        interactive: Boolean
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val cutoff = timestampMs - RETENTION_MS
        val arr = readEncryptedArray(prefs.getString(KEY_SCREEN_EVENTS, null))
        val kept = JSONArray()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            if (obj.optLong("ts", 0L) >= cutoff) {
                kept.put(obj)
            }
        }
        kept.put(
            JSONObject()
                .put("ts", timestampMs)
                .put("type", type)
                .put("interactive", interactive)
        )
        prefs.edit().putString(KEY_SCREEN_EVENTS, encryptString(kept.toString())).apply()
    }

    suspend fun getDetectedSleepCandidates(
        context: Context,
        startUtcMs: Long,
        endUtcMs: Long
    ): List<Map<String, Any?>> = withContext(Dispatchers.IO) {
        val results = mutableListOf<Map<String, Any?>>()

        // Tier 1: Health Connect (READ_SLEEP)
        val tier1 = queryHealthConnect(context, startUtcMs, endUtcMs)
        if (tier1.isNotEmpty()) {
            results.addAll(tier1)
            return@withContext results
        }

        // Tier 2: Android Sleep API (SleepSegmentEvent)
        val tier2 = queryPersistedSleepSegments(context, startUtcMs, endUtcMs)
        if (tier2.isNotEmpty()) {
            results.addAll(tier2)
            return@withContext results
        }

        // Tier 3: Overnight screen-off + charging inactivity heuristic
        val tier3 = computeHeuristicCandidate(context, startUtcMs, endUtcMs)
        if (tier3 != null) {
            results.add(tier3)
        }
        results
    }

    private suspend fun queryHealthConnect(
        context: Context,
        startUtcMs: Long,
        endUtcMs: Long
    ): List<Map<String, Any?>> {
        if (!isHealthConnectAvailable(context)) return emptyList()
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            val granted = client.permissionController.getGrantedPermissions()
            if (!granted.contains(HealthPermission.getReadPermission(SleepSessionRecord::class))) {
                return emptyList()
            }
            val request = ReadRecordsRequest(
                recordType = SleepSessionRecord::class,
                timeRangeFilter = TimeRangeFilter.between(
                    Instant.ofEpochMilli(startUtcMs),
                    Instant.ofEpochMilli(endUtcMs)
                )
            )
            val response = client.readRecords(request)
            response.records.mapNotNull { record ->
                val s = record.startTime
                val e = record.endTime
                if (!e.isAfter(s)) return@mapNotNull null
                val summary = formatStagesSummary(record.stages)
                mapOf(
                    "id" to "sleep_hc_${s.toEpochMilli()}_${e.toEpochMilli()}",
                    "startUtc" to s.toString(),
                    "endUtc" to e.toString(),
                    "source" to "healthConnect",
                    "confidence" to 0.95,
                    "stagesSummary" to summary,
                )
            }
        } catch (_: SecurityException) {
            emptyList()
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun formatStagesSummary(stages: List<SleepSessionRecord.Stage>): String? {
        if (stages.isEmpty()) return null
        var deepMin = 0L
        var remMin = 0L
        var lightMin = 0L
        for (stage in stages) {
            val mins = ((stage.endTime.toEpochMilli() - stage.startTime.toEpochMilli()) / 60_000L)
                .coerceAtLeast(0L)
            when (stage.stage) {
                SleepSessionRecord.STAGE_TYPE_DEEP -> deepMin += mins
                SleepSessionRecord.STAGE_TYPE_REM -> remMin += mins
                SleepSessionRecord.STAGE_TYPE_LIGHT -> lightMin += mins
            }
        }
        val parts = mutableListOf<String>()
        if (deepMin > 0) parts.add("깊은 수면 ${formatHm(deepMin)}")
        if (remMin > 0) parts.add("REM ${formatHm(remMin)}")
        if (lightMin > 0) parts.add("얕은 수면 ${formatHm(lightMin)}")
        return if (parts.isEmpty()) null else parts.joinToString(" · ")
    }

    private fun formatHm(totalMinutes: Long): String {
        val h = totalMinutes / 60
        val m = totalMinutes % 60
        return if (h > 0) "${h}h ${m}m" else "${m}m"
    }

    private fun queryPersistedSleepSegments(
        context: Context,
        startUtcMs: Long,
        endUtcMs: Long
    ): List<Map<String, Any?>> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = readEncryptedArray(prefs.getString(KEY_SEGMENTS, null))
        val out = mutableListOf<Map<String, Any?>>()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val sMs = obj.optLong("startMs", 0L)
            val eMs = obj.optLong("endMs", 0L)
            if (eMs <= startUtcMs || sMs >= endUtcMs || eMs <= sMs) continue
            out.add(
                mapOf(
                    "id" to obj.optString("id", "sleep_api_${sMs}_$eMs"),
                    "startUtc" to Instant.ofEpochMilli(sMs).toString(),
                    "endUtc" to Instant.ofEpochMilli(eMs).toString(),
                    "source" to "sleepApi",
                    "confidence" to 0.75,
                    "stagesSummary" to null,
                )
            )
        }
        return out
    }

    private fun computeHeuristicCandidate(
        context: Context,
        startUtcMs: Long,
        endUtcMs: Long
    ): Map<String, Any?>? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = readEncryptedArray(prefs.getString(KEY_SCREEN_EVENTS, null))
        if (arr.length() < 2) return null

        val zone = ZoneId.systemDefault()
        var bestStart = 0L
        var bestEnd = 0L
        var bestDuration = 0L
        var offStart: Long? = null
        var sawPowerOn = false
        var bestPowered = false

        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val ts = obj.optLong("ts", 0L)
            val type = obj.optString("type")
            if (ts < startUtcMs || ts > endUtcMs) continue
            when (type) {
                "SCREEN_OFF" -> if (offStart == null) {
                    offStart = ts
                    sawPowerOn = false
                }
                "POWER_ON" -> if (offStart != null) sawPowerOn = true
                "SCREEN_ON", "USER_PRESENT" -> {
                    val s = offStart
                    if (s != null && ts > s) {
                        val localStart = ZonedDateTime.ofInstant(Instant.ofEpochMilli(s), zone)
                        val hour = localStart.hour
                        val isOvernight = hour >= 21 || hour < 12
                        val duration = ts - s
                        if (isOvernight && duration >= MIN_HEURISTIC_DURATION_MS && duration > bestDuration) {
                            bestStart = s
                            bestEnd = ts
                            bestDuration = duration
                            bestPowered = sawPowerOn
                        }
                    }
                    offStart = null
                    sawPowerOn = false
                }
            }
        }
        if (bestDuration <= 0L) return null
        val confidence = if (bestPowered) 0.58 else 0.50
        return mapOf(
            "id" to "sleep_heur_${bestStart}_$bestEnd",
            "startUtc" to Instant.ofEpochMilli(bestStart).toString(),
            "endUtc" to Instant.ofEpochMilli(bestEnd).toString(),
            "source" to "heuristic",
            "confidence" to confidence,
            "stagesSummary" to if (bestPowered) "충전 · 화면 꺼짐 기반 추정" else "화면 꺼짐 · 비활동 기반 추정",
        )
    }

    private fun readEncryptedArray(encoded: String?): JSONArray {
        if (encoded.isNullOrEmpty()) return JSONArray()
        return try {
            JSONArray(decryptString(encoded) ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
    }

    private fun getOrCreateKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        keyGen.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return keyGen.generateKey()
    }

    private fun encryptString(plain: String): String {
        val cipher = Cipher.getInstance(AES_GCM)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        val ct = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        val out = ByteArray(iv.size + ct.size)
        System.arraycopy(iv, 0, out, 0, iv.size)
        System.arraycopy(ct, 0, out, iv.size, ct.size)
        return Base64.encodeToString(out, Base64.NO_WRAP)
    }

    private fun decryptString(encoded: String): String? {
        return try {
            val raw = Base64.decode(encoded, Base64.NO_WRAP)
            if (raw.size <= GCM_IV_LEN) return null
            val iv = raw.copyOfRange(0, GCM_IV_LEN)
            val ct = raw.copyOfRange(GCM_IV_LEN, raw.size)
            val cipher = Cipher.getInstance(AES_GCM)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
            String(cipher.doFinal(ct), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }
}
