package com.byhadong.tday

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME
        ).setMethodCallHandler { call, result ->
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

                else -> result.notImplemented()
            }
        }
    }

    companion object {
        private const val CHANNEL_NAME = "com.byhadong.tday/collector"
    }
}
