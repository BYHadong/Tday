package com.byhadong.tday

import android.Manifest
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.Location
import android.location.LocationManager
import android.os.Build
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.util.Locale
import kotlin.math.abs

/**
 * Low-power background dwell tracker.
 *
 * Uses passive + network/fused PendingIntent location updates to detect stays
 * within [DWELL_RADIUS_METERS] (100m) for at least [MIN_DWELL_MS] (15 min) and
 * upserts a LocationVisit payload into TdayNotificationListenerService's queue.
 */
object TdayLocationDwellTracker {
    private const val PREFS_NAME = "tday_location_dwell_prefs"
    private const val KEY_ENABLED = "location_tracking_enabled"
    private const val KEY_ANCHOR_LAT = "anchor_lat"
    private const val KEY_ANCHOR_LNG = "anchor_lng"
    private const val KEY_ANCHOR_START_MS = "anchor_start_ms"
    private const val KEY_ANCHOR_VISIT_ID = "anchor_visit_id"
    private const val KEY_ANCHOR_LABEL = "anchor_label"
    private const val KEY_HAS_ANCHOR = "has_anchor"

    private const val DWELL_RADIUS_METERS = 100f
    private const val MIN_DWELL_MS = 15L * 60L * 1000L
    private const val NETWORK_MIN_TIME_MS = 5L * 60L * 1000L
    private const val NETWORK_MIN_DISTANCE_M = 50f
    private const val PASSIVE_MIN_TIME_MS = 2L * 60L * 1000L
    private const val PASSIVE_MIN_DISTANCE_M = 30f

    fun isEnabled(context: Context): Boolean {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_ENABLED, true)
    }

    fun setEnabled(context: Context, enabled: Boolean) {
        context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ENABLED, enabled)
            .apply()
        if (enabled) {
            startIfPermitted(context)
        } else {
            stop(context)
        }
    }

    fun hasForegroundLocationPermission(context: Context): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    fun hasBackgroundLocationPermission(context: Context): Boolean {
        if (!hasForegroundLocationPermission(context)) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_BACKGROUND_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun startIfPermitted(context: Context): Boolean {
        if (!isEnabled(context) || !hasForegroundLocationPermission(context)) {
            return false
        }
        val lm = context.applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            ?: return false
        val pi = locationPendingIntent(context.applicationContext)
        try {
            if (lm.allProviders.contains(LocationManager.PASSIVE_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.PASSIVE_PROVIDER,
                    PASSIVE_MIN_TIME_MS,
                    PASSIVE_MIN_DISTANCE_M,
                    pi,
                )
            }
            if (lm.allProviders.contains(LocationManager.NETWORK_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    NETWORK_MIN_TIME_MS,
                    NETWORK_MIN_DISTANCE_M,
                    pi,
                )
            }
            seedFromLastKnown(context.applicationContext, lm)
            return true
        } catch (_: SecurityException) {
            return false
        } catch (_: Exception) {
            return false
        }
    }

    fun stop(context: Context) {
        val lm = context.applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            ?: return
        try {
            lm.removeUpdates(locationPendingIntent(context.applicationContext))
        } catch (_: Exception) {
            // Ignore cleanup failure
        }
    }

    private fun seedFromLastKnown(context: Context, lm: LocationManager) {
        val providers = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER,
        )
        var best: Location? = null
        for (provider in providers) {
            try {
                if (!lm.allProviders.contains(provider)) continue
                val loc = lm.getLastKnownLocation(provider) ?: continue
                if (best == null || loc.time > best.time) {
                    best = loc
                }
            } catch (_: SecurityException) {
                // Ignore provider without permission
            }
        }
        if (best != null) {
            onLocationReceived(context, best)
        }
    }

    fun onLocationReceived(context: Context, location: Location) {
        if (!isEnabled(context)) return
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val nowMs = if (location.time > 0L) location.time else System.currentTimeMillis()
        val hasAnchor = prefs.getBoolean(KEY_HAS_ANCHOR, false)

        if (!hasAnchor) {
            startAnchor(context, prefs, location, nowMs)
            return
        }

        val anchorLat = java.lang.Double.longBitsToDouble(prefs.getLong(KEY_ANCHOR_LAT, 0L))
        val anchorLng = java.lang.Double.longBitsToDouble(prefs.getLong(KEY_ANCHOR_LNG, 0L))
        val anchorStartMs = prefs.getLong(KEY_ANCHOR_START_MS, nowMs)
        val visitId = prefs.getString(KEY_ANCHOR_VISIT_ID, null) ?: "dwell_$anchorStartMs"
        val anchorLabel = prefs.getString(KEY_ANCHOR_LABEL, null)

        val distance = FloatArray(1)
        Location.distanceBetween(anchorLat, anchorLng, location.latitude, location.longitude, distance)

        if (distance[0] <= DWELL_RADIUS_METERS) {
            val dwellMs = nowMs - anchorStartMs
            if (dwellMs >= MIN_DWELL_MS) {
                val label = anchorLabel ?: resolvePlaceLabel(context, anchorLat, anchorLng).also {
                    prefs.edit().putString(KEY_ANCHOR_LABEL, it).apply()
                }
                val visitJson = JSONObject().apply {
                    put("id", visitId)
                    put("label", label)
                    put("latitude", anchorLat)
                    put("longitude", anchorLng)
                    put("activityType", "stay")
                    put("arrivedAtMs", anchorStartMs)
                    put("departedAtMs", nowMs)
                }
                TdayNotificationListenerService.upsertGeofenceVisit(context, visitJson)
            }
        } else {
            // Moved away from anchor (> 100m); flush final departure if 15m+ dwell was reached.
            val dwellMs = nowMs - anchorStartMs
            if (dwellMs >= MIN_DWELL_MS) {
                val label = anchorLabel ?: resolvePlaceLabel(context, anchorLat, anchorLng)
                val visitJson = JSONObject().apply {
                    put("id", visitId)
                    put("label", label)
                    put("latitude", anchorLat)
                    put("longitude", anchorLng)
                    put("activityType", "stay")
                    put("arrivedAtMs", anchorStartMs)
                    put("departedAtMs", nowMs)
                }
                TdayNotificationListenerService.upsertGeofenceVisit(context, visitJson)
            }
            startAnchor(context, prefs, location, nowMs)
        }
    }

    private fun startAnchor(
        context: Context,
        prefs: android.content.SharedPreferences,
        location: Location,
        nowMs: Long,
    ) {
        val visitId = "dwell_${nowMs}_${abs((location.latitude * 1000).toInt())}"
        prefs.edit()
            .putBoolean(KEY_HAS_ANCHOR, true)
            .putLong(KEY_ANCHOR_LAT, java.lang.Double.doubleToRawLongBits(location.latitude))
            .putLong(KEY_ANCHOR_LNG, java.lang.Double.doubleToRawLongBits(location.longitude))
            .putLong(KEY_ANCHOR_START_MS, nowMs)
            .putString(KEY_ANCHOR_VISIT_ID, visitId)
            .remove(KEY_ANCHOR_LABEL)
            .apply()
    }

    @Suppress("DEPRECATION")
    private fun resolvePlaceLabel(context: Context, lat: Double, lng: Double): String {
        return try {
            if (!Geocoder.isPresent()) {
                return formatCoords(lat, lng)
            }
            val geocoder = Geocoder(context, Locale.KOREA)
            val addresses = geocoder.getFromLocation(lat, lng, 1)
            val addr = addresses?.firstOrNull()
            if (addr != null) {
                val parts = listOfNotNull(
                    addr.locality ?: addr.subAdminArea,
                    addr.thoroughfare ?: addr.subLocality,
                    addr.featureName?.takeIf { it != addr.thoroughfare },
                ).distinct()
                if (parts.isNotEmpty()) {
                    parts.take(2).joinToString(" ")
                } else {
                    formatCoords(lat, lng)
                }
            } else {
                formatCoords(lat, lng)
            }
        } catch (_: Exception) {
            formatCoords(lat, lng)
        }
    }

    private fun formatCoords(lat: Double, lng: Double): String {
        return String.format(Locale.US, "%.4f, %.4f", lat, lng)
    }

    private fun locationPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, TdayLocationUpdatesReceiver::class.java)
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getBroadcast(context, 4102, intent, flags)
    }
}

class TdayLocationUpdatesReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val location: Location? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(LocationManager.KEY_LOCATION_CHANGED, Location::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(LocationManager.KEY_LOCATION_CHANGED)
        }
        if (location != null) {
            TdayLocationDwellTracker.onLocationReceived(context, location)
        }
    }
}

class TdayBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            try {
                val pkgInfo = context.packageManager.getPackageInfo(context.packageName, 0)
                val currentCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    pkgInfo.longVersionCode
                } else {
                    @Suppress("DEPRECATION")
                    pkgInfo.versionCode.toLong()
                }
                val prefs = context.getSharedPreferences("tday_collector_queue", Context.MODE_PRIVATE)
                val prevCode = prefs.getLong("last_installed_version_code", 0L)
                if (action == Intent.ACTION_MY_PACKAGE_REPLACED || currentCode > prevCode) {
                    prefs.edit()
                        .putLong("last_installed_version_code", currentCode)
                        .putLong("last_upgraded_at_ms", System.currentTimeMillis())
                        .apply()
                    // Clear stale temporary cache files left by older app versions.
                    context.cacheDir?.listFiles()?.forEach { file ->
                        if (file.isFile && file.name.startsWith("tday_tmp_")) {
                            try { file.delete() } catch (_: Exception) {}
                        }
                    }
                }
            } catch (_: Exception) {
                // Non-fatal: still restart permitted background collectors below.
            }
            TdayLocationDwellTracker.startIfPermitted(context)
            TdayPhoneWearListenerService.ensureLocalCapability(context)
            if (TdaySleepDetector.hasActivityRecognitionPermission(context)) {
                TdaySleepDetector.registerSleepApiUpdates(context)
            }
        }
    }
}
