package com.byhadong.tday

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.OpenableColumns
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.SleepSessionRecord
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingPermissionRequestCode: Int? = null
    private var pendingSleepPermResult: MethodChannel.Result? = null
    private val activityScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureNotificationChannel()
        TdayLocationDwellTracker.startIfPermitted(applicationContext)
        TdayPhoneWearListenerService.ensureLocalCapability(applicationContext)
        TdaySleepDetector.registerScreenStateObserver(applicationContext)
        val storageHelper = TdayVaultDbHelper(applicationContext)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            STORAGE_CHANNEL_NAME
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "readJson" -> {
                    val key = call.argument<String>("key") ?: ""
                    result.success(storageHelper.readJson(key))
                }

                "writeJson" -> {
                    val key = call.argument<String>("key") ?: ""
                    val value = call.argument<String>("value") ?: ""
                    storageHelper.writeJson(key, value)
                    result.success(null)
                }

                "deleteKey" -> {
                    val key = call.argument<String>("key") ?: ""
                    storageHelper.deleteKey(key)
                    result.success(null)
                }

                "clearAll" -> {
                    storageHelper.clearAll()
                    result.success(null)
                }

                "getBackupDirectory" -> {
                    val dir = java.io.File(filesDir, "backups")
                    if (!dir.exists()) dir.mkdirs()
                    result.success(dir.absolutePath)
                }

                "getOrCreateDeviceKey" -> {
                    var secret = storageHelper.readJson(DEVICE_SECRET_KEY)
                    if (secret.isNullOrEmpty()) {
                        val bytes = ByteArray(32)
                        SecureRandom().nextBytes(bytes)
                        secret = Base64.encodeToString(bytes, Base64.NO_WRAP)
                        storageHelper.writeJson(DEVICE_SECRET_KEY, secret)
                    }
                    result.success(secret)
                }

                "pickFile" -> {
                    if (pendingPickResult != null) {
                        result.error("PICK_IN_PROGRESS", "File picker already active", null)
                        return@setMethodCallHandler
                    }
                    pendingPickResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    startActivityForResult(intent, REQUEST_PICK_FILE)
                }

                "saveFile" -> {
                    if (pendingSaveResult != null) {
                        result.error("SAVE_IN_PROGRESS", "File saver already active", null)
                        return@setMethodCallHandler
                    }
                    val suggestedName = call.argument<String>("suggestedName") ?: "tday_backup.tdayenc"
                    val bytes = call.argument<ByteArray>("bytes")
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    if (bytes == null) {
                        result.error("INVALID_ARGS", "Missing bytes argument", null)
                        return@setMethodCallHandler
                    }
                    pendingSaveResult = result
                    pendingSaveBytes = bytes
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = mimeType
                        putExtra(Intent.EXTRA_TITLE, suggestedName)
                    }
                    startActivityForResult(intent, REQUEST_SAVE_FILE)
                }

                "readClipboardImage" -> {
                    val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    val clip = clipboard?.primaryClip
                    var bytes: ByteArray? = null
                    if (clip != null && clip.itemCount > 0) {
                        val uri = clip.getItemAt(0).uri
                        if (uri != null) {
                            val mime = contentResolver.getType(uri) ?: ""
                            if (mime.startsWith("image/")) {
                                bytes = try {
                                    contentResolver.openInputStream(uri)?.use { it.readBytes() }
                                } catch (_: Exception) {
                                    null
                                }
                            }
                        }
                    }
                    result.success(bytes)
                }

                "decodeTextBytes" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("INVALID_ARGS", "Missing bytes argument", null)
                        return@setMethodCallHandler
                    }
                    activityScope.launch {
                        val text = withContext(Dispatchers.Default) {
                            TdayOcrHelper.decodeTextBytes(bytes)
                        }
                        result.success(text)
                    }
                }

                "recognizeImageOcr" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("INVALID_ARGS", "Missing bytes argument", null)
                        return@setMethodCallHandler
                    }
                    activityScope.launch {
                        try {
                            val ocrResult = withContext(Dispatchers.Default) {
                                TdayOcrHelper.recognizeImageBytes(bytes)
                            }
                            result.success(ocrResult)
                        } catch (e: Exception) {
                            result.error("OCR_ERROR", e.message ?: "OCR failed", null)
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }

        val collectorChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME
        )
        PhoneAudioVault.onChunkSealedListener = { chunkId ->
            runOnUiThread {
                collectorChannel.invokeMethod(
                    "onWatchVoiceChunkReceived",
                    mapOf("chunkId" to chunkId),
                )
            }
        }
        collectorChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationListenerEnabled" -> {
                    val enabled = Settings.Secure.getString(
                        contentResolver,
                        "enabled_notification_listeners"
                    )?.contains(packageName) == true
                    result.success(enabled)
                }

                "openNotificationListenerSettings" -> {
                    val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                }

                "openAppDetailsSettings" -> {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null)
                    ).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                }

                "openBatteryOptimizationSettings" -> {
                    val opened = try {
                        val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        true
                    } catch (_: Exception) {
                        val fallback = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(fallback)
                        true
                    }
                    result.success(opened)
                }

                "drainQueuedNotifications" -> {
                    result.success(TdayNotificationListenerService.drainQueuedNotifications(this))
                }

                "clearQueuedNotifications" -> {
                    TdayNotificationListenerService.clearQueuedNotifications(this)
                    result.success(true)
                }

                "drainGeofenceVisits" -> {
                    result.success(TdayNotificationListenerService.drainGeofenceVisits(this))
                }

                "recordGeofenceVisit" -> {
                    val label = call.argument<String>("label") ?: ""
                    val latitude = call.argument<Double>("latitude") ?: 0.0
                    val longitude = call.argument<Double>("longitude") ?: 0.0
                    val activityType = call.argument<String>("activityType") ?: "STILL"
                    val arrivedAtMs = call.argument<Number>("arrivedAtMs")?.toLong()
                        ?: System.currentTimeMillis()
                    val departedAtMs = call.argument<Number>("departedAtMs")?.toLong()
                    val id = TdayNotificationListenerService.recordGeofenceVisit(
                        context = this,
                        label = label,
                        latitude = latitude,
                        longitude = longitude,
                        activityType = activityType,
                        arrivedAtMs = arrivedAtMs,
                        departedAtMs = departedAtMs
                    )
                    result.success(id)
                }

                "getPermissionStatus" -> {
                    result.success(buildPermissionStatusMap())
                }

                "requestPostNotificationsPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (hasPostNotificationsPermission()) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (pendingPermissionResult != null) {
                        result.error("PERMISSION_IN_PROGRESS", "Permission request already active", null)
                        return@setMethodCallHandler
                    }
                    pendingPermissionResult = result
                    pendingPermissionRequestCode = REQUEST_POST_NOTIFICATIONS
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        REQUEST_POST_NOTIFICATIONS
                    )
                }

                "requestLocationPermission" -> {
                    val backgroundOnly = call.argument<Boolean>("backgroundOnly") ?: false
                    if (!TdayLocationDwellTracker.hasForegroundLocationPermission(this)) {
                        if (pendingPermissionResult != null) {
                            result.error("PERMISSION_IN_PROGRESS", "Permission request already active", null)
                            return@setMethodCallHandler
                        }
                        pendingPermissionResult = result
                        pendingPermissionRequestCode = REQUEST_FOREGROUND_LOCATION
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(
                                Manifest.permission.ACCESS_FINE_LOCATION,
                                Manifest.permission.ACCESS_COARSE_LOCATION
                            ),
                            REQUEST_FOREGROUND_LOCATION
                        )
                        return@setMethodCallHandler
                    }
                    if (backgroundOnly &&
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                        !TdayLocationDwellTracker.hasBackgroundLocationPermission(this)
                    ) {
                        if (pendingPermissionResult != null) {
                            result.error("PERMISSION_IN_PROGRESS", "Permission request already active", null)
                            return@setMethodCallHandler
                        }
                        pendingPermissionResult = result
                        pendingPermissionRequestCode = REQUEST_BACKGROUND_LOCATION
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
                            REQUEST_BACKGROUND_LOCATION
                        )
                        return@setMethodCallHandler
                    }
                    TdayLocationDwellTracker.startIfPermitted(applicationContext)
                    result.success(true)
                }

                "setLocationTrackingEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    TdayLocationDwellTracker.setEnabled(applicationContext, enabled)
                    result.success(true)
                }

                "getNotificationFilterPrefs" -> {
                    val prefs = TdayNotificationFilter.loadPrefs(applicationContext)
                    result.success(
                        mapOf(
                            "financeAppsEnabled" to prefs.financeAppsEnabled,
                            "smsEnabled" to prefs.smsEnabled,
                            "kakaoAlimtalkEnabled" to prefs.kakaoAlimtalkEnabled
                        )
                    )
                }

                "setNotificationFilterPrefs" -> {
                    val financeAppsEnabled = call.argument<Boolean>("financeAppsEnabled") ?: true
                    val smsEnabled = call.argument<Boolean>("smsEnabled") ?: true
                    val kakaoAlimtalkEnabled = call.argument<Boolean>("kakaoAlimtalkEnabled") ?: true
                    TdayNotificationFilter.savePrefs(
                        applicationContext,
                        TdayNotificationFilter.FilterPrefs(
                            financeAppsEnabled = financeAppsEnabled,
                            smsEnabled = smsEnabled,
                            kakaoAlimtalkEnabled = kakaoAlimtalkEnabled
                        )
                    )
                    result.success(true)
                }

                "postLocalNotification" -> {
                    val id = call.argument<Number>("id")?.toInt() ?: 1001
                    val title = call.argument<String>("title") ?: "Tday"
                    val body = call.argument<String>("body") ?: ""
                    result.success(postLocalReminderNotification(id, title, body))
                }

                "listVoiceChunks" -> {
                    val list = PhoneAudioVault(applicationContext).listChunks().map { it.toMap() }
                    result.success(list)
                }

                "readVoiceChunkBytes" -> {
                    val chunkId = call.argument<String>("chunkId") ?: ""
                    if (chunkId.isEmpty()) {
                        result.success(null)
                    } else {
                        result.success(PhoneAudioVault(applicationContext).unsealChunkBytes(chunkId))
                    }
                }

                "markVoiceChunkTranscribed" -> {
                    val chunkId = call.argument<String>("chunkId") ?: ""
                    val transcribedAtUtcMs = call.argument<Number>("transcribedAtUtcMs")?.toLong()
                        ?: System.currentTimeMillis()
                    val rec = if (chunkId.isNotEmpty()) {
                        PhoneAudioVault(applicationContext).markTranscribed(chunkId, transcribedAtUtcMs)
                    } else {
                        null
                    }
                    if (rec != null) {
                        java.util.concurrent.Executors.newSingleThreadExecutor().execute {
                            TdayPhoneWearListenerService.sendTranscribedToWatches(
                                applicationContext,
                                rec.chunkId,
                                rec.sha256,
                                rec.audioSha256,
                                transcribedAtUtcMs,
                            )
                        }
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }

                "revokeVoiceChunks" -> {
                    val cutoffUtcMs = call.argument<Number>("cutoffUtcMs")?.toLong() ?: 0L
                    val epoch = call.argument<Number>("epoch")?.toLong() ?: 0L
                    val forceRevoke = call.argument<Boolean>("forceRevoke") ?: false
                    val chunkIds = call.argument<List<String>>("chunkIds") ?: emptyList()
                    val outcomes = PhoneAudioVault(applicationContext).revokeRecent(
                        cutoffUtcMs = cutoffUtcMs,
                        epoch = epoch,
                        forceRevoke = forceRevoke,
                        chunkIds = chunkIds,
                    )
                    result.success(
                        outcomes.mapValues { (_, v) ->
                            when (v) {
                                PhoneAudioVault.RevokeOutcome.ForceRevokedWiped -> "FORCE_REVOKED_WIPED"
                                PhoneAudioVault.RevokeOutcome.GuardBlockedUntranscribed -> "GUARD_BLOCKED_UNTRANSCRIBED"
                                PhoneAudioVault.RevokeOutcome.AlreadyProcessed -> "ALREADY_PROCESSED"
                                PhoneAudioVault.RevokeOutcome.NotFound -> "NOT_FOUND"
                            }
                        }
                    )
                }

                "getPhoneVoiceCaptureStatus" -> {
                    result.success(TdayPhoneVoiceRecorderService.currentStatusMap())
                }

                "togglePhoneVoiceCapture" -> {
                    if (TdayPhoneVoiceRecorderService.isBackupEnabledState) {
                        TdayPhoneVoiceRecorderService.disableBackup(this)
                        result.success(TdayPhoneVoiceRecorderService.currentStatusMap())
                    } else if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                        TdayPhoneVoiceRecorderService.enableBackup(this)
                        result.success(TdayPhoneVoiceRecorderService.currentStatusMap())
                    } else {
                        if (pendingPermissionResult != null) {
                            result.error("PERMISSION_IN_PROGRESS", "Permission request already active", null)
                            return@setMethodCallHandler
                        }
                        pendingPermissionResult = result
                        pendingPermissionRequestCode = REQUEST_RECORD_AUDIO
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.RECORD_AUDIO),
                            REQUEST_RECORD_AUDIO,
                        )
                    }
                }

                "getSleepPermissionStatus" -> {
                    activityScope.launch {
                        val status = TdaySleepDetector.getSleepPermissionStatus(applicationContext)
                        result.success(status)
                    }
                }

                "requestSleepPermissions" -> {
                    if (TdaySleepDetector.isHealthConnectAvailable(applicationContext)) {
                        if (pendingSleepPermResult != null) {
                            result.error("PERMISSION_IN_PROGRESS", "Sleep permission request active", null)
                            return@setMethodCallHandler
                        }
                        pendingSleepPermResult = result
                        try {
                            val contract = PermissionController.createRequestPermissionResultContract()
                            val intent = contract.createIntent(
                                this,
                                setOf(HealthPermission.getReadPermission(SleepSessionRecord::class))
                            )
                            startActivityForResult(intent, REQUEST_HEALTH_CONNECT_SLEEP)
                        } catch (_: Exception) {
                            pendingSleepPermResult = null
                            requestActivityRecognitionForSleep(result)
                        }
                    } else {
                        requestActivityRecognitionForSleep(result)
                    }
                }

                "registerSleepApiUpdates" -> {
                    result.success(TdaySleepDetector.registerSleepApiUpdates(applicationContext))
                }

                "unregisterSleepApiUpdates" -> {
                    result.success(TdaySleepDetector.unregisterSleepApiUpdates(applicationContext))
                }

                "getDetectedSleepCandidates" -> {
                    val startUtcMs = call.argument<Number>("startUtcMs")?.toLong()
                        ?: (System.currentTimeMillis() - 36L * 60L * 60L * 1000L)
                    val endUtcMs = call.argument<Number>("endUtcMs")?.toLong()
                        ?: System.currentTimeMillis()
                    activityScope.launch {
                        val candidates = withContext(Dispatchers.IO) {
                            TdaySleepDetector.getDetectedSleepCandidates(
                                applicationContext,
                                startUtcMs,
                                endUtcMs
                            )
                        }
                        result.success(candidates)
                    }
                }

                "hasUsageAccessPermission" -> {
                    result.success(TdayUsageStatsCollector.hasUsageAccess(applicationContext))
                }

                "openUsageAccessSettings" -> {
                    result.success(TdayUsageStatsCollector.openUsageAccessSettings(this))
                }

                "queryUsageSessions" -> {
                    val startUtcMs = call.argument<Number>("startUtcMs")?.toLong()
                        ?: (System.currentTimeMillis() - 48L * 60L * 60L * 1000L)
                    val endUtcMs = call.argument<Number>("endUtcMs")?.toLong()
                        ?: System.currentTimeMillis()
                    activityScope.launch {
                        val sessions = withContext(Dispatchers.IO) {
                            TdayUsageStatsCollector.queryUsageSessions(
                                applicationContext,
                                startUtcMs,
                                endUtcMs,
                            )
                        }
                        result.success(sessions)
                    }
                }

                "drainMediaSessions" -> {
                    result.success(TdayNotificationListenerService.drainMediaSessions(applicationContext))
                }

                "getAppInstallInfo" -> {
                    val info = try {
                        val pkgInfo = packageManager.getPackageInfo(packageName, 0)
                        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pkgInfo.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pkgInfo.versionCode.toLong()
                        }
                        val installer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            packageManager.getInstallSourceInfo(packageName).installingPackageName
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getInstallerPackageName(packageName)
                        }
                        mapOf(
                            "versionName" to (pkgInfo.versionName ?: "0.2.8"),
                            "versionCode" to versionCode,
                            "installerPackage" to installer,
                            "isPlayStoreInstall" to (installer == "com.android.vending"),
                        )
                    } catch (_: Exception) {
                        mapOf(
                            "versionName" to "0.2.8",
                            "versionCode" to 0L,
                            "installerPackage" to null,
                            "isPlayStoreInstall" to false,
                        )
                    }
                    result.success(info)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun requestActivityRecognitionForSleep(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            TdaySleepDetector.hasActivityRecognitionPermission(applicationContext)
        ) {
            TdaySleepDetector.registerSleepApiUpdates(applicationContext)
            activityScope.launch {
                result.success(TdaySleepDetector.getSleepPermissionStatus(applicationContext))
            }
            return
        }
        if (pendingPermissionResult != null) {
            result.error("PERMISSION_IN_PROGRESS", "Permission request already active", null)
            return
        }
        pendingPermissionResult = result
        pendingPermissionRequestCode = REQUEST_ACTIVITY_RECOGNITION
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
            REQUEST_ACTIVITY_RECOGNITION
        )
    }

    override fun onDestroy() {
        PhoneAudioVault.onChunkSealedListener = null
        TdaySleepDetector.unregisterScreenStateObserver(applicationContext)
        activityScope.cancel()
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        TdayLocationDwellTracker.startIfPermitted(applicationContext)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (pendingPermissionRequestCode != requestCode) return
        val callback = pendingPermissionResult ?: return
        pendingPermissionResult = null
        pendingPermissionRequestCode = null

        val granted = when (requestCode) {
            REQUEST_POST_NOTIFICATIONS -> hasPostNotificationsPermission()
            REQUEST_FOREGROUND_LOCATION -> {
                val ok = TdayLocationDwellTracker.hasForegroundLocationPermission(this)
                if (ok) TdayLocationDwellTracker.startIfPermitted(applicationContext)
                ok
            }
            REQUEST_BACKGROUND_LOCATION -> {
                val ok = TdayLocationDwellTracker.hasBackgroundLocationPermission(this)
                if (ok) TdayLocationDwellTracker.startIfPermitted(applicationContext)
                ok
            }
            REQUEST_RECORD_AUDIO -> {
                val ok = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.RECORD_AUDIO,
                ) == PackageManager.PERMISSION_GRANTED
                if (ok) {
                    TdayPhoneVoiceRecorderService.enableBackup(this)
                }
                callback.success(TdayPhoneVoiceRecorderService.currentStatusMap())
                return
            }
            REQUEST_ACTIVITY_RECOGNITION -> {
                val ok = TdaySleepDetector.hasActivityRecognitionPermission(applicationContext)
                if (ok) {
                    TdaySleepDetector.registerSleepApiUpdates(applicationContext)
                }
                activityScope.launch {
                    callback.success(TdaySleepDetector.getSleepPermissionStatus(applicationContext))
                }
                return
            }
            else -> grantResults.any { it == PackageManager.PERMISSION_GRANTED }
        }
        callback.success(granted)
    }

    private fun hasPostNotificationsPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return false
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun buildPermissionStatusMap(): Map<String, Any> {
        val listenerEnabled = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners"
        )?.contains(packageName) == true
        return mapOf(
            "notificationListenerEnabled" to listenerEnabled,
            "postNotificationsGranted" to hasPostNotificationsPermission(),
            "foregroundLocationGranted" to TdayLocationDwellTracker.hasForegroundLocationPermission(this),
            "backgroundLocationGranted" to TdayLocationDwellTracker.hasBackgroundLocationPermission(this),
            "locationTrackingEnabled" to TdayLocationDwellTracker.isEnabled(applicationContext),
            "batteryOptimizationIgnored" to isIgnoringBatteryOptimizations(),
            "usageAccessGranted" to TdayUsageStatsCollector.hasUsageAccess(applicationContext)
        )
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val channel = NotificationChannel(
            REMINDER_CHANNEL_ID,
            "Tday 일정·알림",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "Tday 리마인더 및 가계부 알림"
        }
        manager.createNotificationChannel(channel)
    }

    private fun postLocalReminderNotification(id: Int, title: String, body: String): Boolean {
        if (!hasPostNotificationsPermission()) return false
        ensureNotificationChannel()
        val notification = NotificationCompat.Builder(this, REMINDER_CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
        return try {
            NotificationManagerCompat.from(this).notify(id, notification)
            true
        } catch (_: SecurityException) {
            false
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_PICK_FILE) {
            val callback = pendingPickResult ?: return
            pendingPickResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }
            val uri = data.data!!
            try {
                var displayName = "imported_file"
                contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0 && cursor.moveToFirst()) {
                        displayName = cursor.getString(nameIdx) ?: displayName
                    }
                }
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (bytes == null) {
                    callback.success(null)
                    return
                }
                callback.success(
                    mapOf(
                        "name" to displayName,
                        "bytes" to bytes,
                        "path" to uri.toString()
                    )
                )
            } catch (e: Exception) {
                callback.error("PICK_FAILED", e.message, null)
            }
            return
        }

        if (requestCode == REQUEST_HEALTH_CONNECT_SLEEP) {
            val callback = pendingSleepPermResult ?: return
            pendingSleepPermResult = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                !TdaySleepDetector.hasActivityRecognitionPermission(applicationContext)
            ) {
                requestActivityRecognitionForSleep(callback)
                return
            }
            TdaySleepDetector.registerSleepApiUpdates(applicationContext)
            activityScope.launch {
                callback.success(TdaySleepDetector.getSleepPermissionStatus(applicationContext))
            }
            return
        }

        if (requestCode == REQUEST_SAVE_FILE) {
            val callback = pendingSaveResult ?: return
            val bytes = pendingSaveBytes
            pendingSaveResult = null
            pendingSaveBytes = null
            if (resultCode != Activity.RESULT_OK || data?.data == null || bytes == null) {
                callback.success(null)
                return
            }
            val uri = data.data!!
            try {
                contentResolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                }
                callback.success(uri.toString())
            } catch (e: Exception) {
                callback.error("SAVE_FAILED", e.message, null)
            }
        }
    }

    companion object {
        private const val CHANNEL_NAME = "com.byhadong.tday/collector"
        private const val STORAGE_CHANNEL_NAME = "com.byhadong.tday/storage"
        private const val DEVICE_SECRET_KEY = "__tday_device_secret_v1"
        private const val REQUEST_PICK_FILE = 4101
        private const val REQUEST_SAVE_FILE = 4102
        private const val REQUEST_POST_NOTIFICATIONS = 4201
        private const val REQUEST_FOREGROUND_LOCATION = 4202
        private const val REQUEST_BACKGROUND_LOCATION = 4203
        private const val REQUEST_RECORD_AUDIO = 4204
        private const val REQUEST_ACTIVITY_RECOGNITION = 4205
        private const val REQUEST_HEALTH_CONNECT_SLEEP = 4206
        private const val REMINDER_CHANNEL_ID = "tday_reminders"
    }
}

private class TdayVaultDbHelper(context: Context) :
    SQLiteOpenHelper(context, DB_NAME, null, DB_VERSION) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS $TABLE_NAME (" +
                "k TEXT PRIMARY KEY, " +
                "v TEXT NOT NULL)"
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        onCreate(db)
    }

    fun readJson(key: String): String? {
        val db = readableDatabase
        db.rawQuery("SELECT v FROM $TABLE_NAME WHERE k = ?", arrayOf(key)).use { cursor ->
            if (!cursor.moveToFirst()) return null
            val encoded = cursor.getString(0) ?: return null
            return decryptValue(encoded)
        }
    }

    fun writeJson(key: String, value: String) {
        val encrypted = encryptValue(value)
        val cv = ContentValues().apply {
            put("k", key)
            put("v", encrypted)
        }
        writableDatabase.insertWithOnConflict(
            TABLE_NAME,
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE
        )
    }

    fun deleteKey(key: String) {
        writableDatabase.delete(TABLE_NAME, "k = ?", arrayOf(key))
    }

    fun clearAll() {
        writableDatabase.delete(TABLE_NAME, null, null)
    }

    private fun getOrCreateKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing

        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE
        )
        keyGenerator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return keyGenerator.generateKey()
    }

    private fun encryptValue(plaintext: String): String {
        val cipher = Cipher.getInstance(AES_GCM_NO_PADDING)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        val ct = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + ct.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ct, 0, combined, iv.size, ct.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptValue(encoded: String): String? {
        return try {
            val combined = Base64.decode(encoded, Base64.NO_WRAP)
            if (combined.size <= GCM_IV_LENGTH) return null
            val iv = combined.copyOfRange(0, GCM_IV_LENGTH)
            val ct = combined.copyOfRange(GCM_IV_LENGTH, combined.size)
            val cipher = Cipher.getInstance(AES_GCM_NO_PADDING)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
            String(cipher.doFinal(ct), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        private const val DB_NAME = "tday_vault.db"
        private const val DB_VERSION = 1
        private const val TABLE_NAME = "vault_kv"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "tday_vault_aes256"
        private const val AES_GCM_NO_PADDING = "AES/GCM/NoPadding"
        private const val GCM_IV_LENGTH = 12
    }
}
