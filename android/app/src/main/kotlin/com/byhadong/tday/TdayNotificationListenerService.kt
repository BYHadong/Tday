package com.byhadong.tday

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Captures posted notifications into private SharedPreferences without logging
 * personal notification text.
 */
class TdayNotificationListenerService : NotificationListenerService() {

    override fun onListenerConnected() {
        super.onListenerConnected()
        TdayLocationDwellTracker.startIfPermitted(applicationContext)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == packageName) return

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val rawText = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT))
            ?.toString()?.trim().orEmpty()
        val text = if (rawText.isNotEmpty()) {
            rawText
        } else {
            extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
                ?.mapNotNull { it?.toString()?.trim() }
                ?.filter { it.isNotEmpty() }
                ?.joinToString("\n")
                .orEmpty()
        }
        if (title.isEmpty() && text.isEmpty()) return

        if (!TdayNotificationFilter.shouldCapture(applicationContext, pkg, title, text)) {
            return
        }

        val entry = JSONObject().apply {
            put("id", "${sbn.key}_${sbn.postTime}")
            put("packageName", pkg)
            put("title", title)
            put("text", text)
            put("postedAtMs", sbn.postTime)
        }
        appendToQueue(applicationContext, KEY_NOTIFICATIONS, entry)
    }

    companion object {
        private const val PREFS_NAME = "tday_collector_queue"
        private const val KEY_NOTIFICATIONS = "queued_notifications"
        private const val KEY_VISITS = "queued_geofence_visits"
        private const val MAX_QUEUE_SIZE = 500
        private val queueLock = Any()

        fun drainQueuedNotifications(context: Context): List<Map<String, Any?>> {
            return drainQueue(context, KEY_NOTIFICATIONS)
        }

        fun clearQueuedNotifications(context: Context) {
            clearQueue(context, KEY_NOTIFICATIONS)
        }

        fun recordGeofenceVisit(
            context: Context,
            label: String,
            latitude: Double,
            longitude: Double,
            activityType: String,
            arrivedAtMs: Long,
            departedAtMs: Long?
        ): String {
            val id = UUID.randomUUID().toString()
            val entry = JSONObject().apply {
                put("id", id)
                put("label", label)
                put("latitude", latitude)
                put("longitude", longitude)
                put("activityType", activityType)
                put("arrivedAtMs", arrivedAtMs)
                if (departedAtMs != null) {
                    put("departedAtMs", departedAtMs)
                }
            }
            appendToQueue(context, KEY_VISITS, entry)
            return id
        }

        fun drainGeofenceVisits(context: Context): List<Map<String, Any?>> {
            return drainQueue(context, KEY_VISITS)
        }

        fun upsertGeofenceVisit(context: Context, entry: JSONObject) {
            val id = entry.optString("id", "")
            if (id.isEmpty()) {
                appendToQueue(context, KEY_VISITS, entry)
                return
            }
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_VISITS, "[]") ?: "[]"
                val array = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    JSONArray()
                }
                var replaced = false
                for (i in 0 until array.length()) {
                    val existing = array.optJSONObject(i) ?: continue
                    if (existing.optString("id", "") == id) {
                        array.put(i, entry)
                        replaced = true
                        break
                    }
                }
                if (!replaced) {
                    array.put(entry)
                }
                val trimmed = if (array.length() > MAX_QUEUE_SIZE) {
                    val start = array.length() - MAX_QUEUE_SIZE
                    JSONArray().apply {
                        for (i in start until array.length()) {
                            put(array.get(i))
                        }
                    }
                } else {
                    array
                }
                prefs.edit().putString(KEY_VISITS, trimmed.toString()).apply()
            }
        }

        private fun appendToQueue(context: Context, key: String, entry: JSONObject) {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(key, "[]") ?: "[]"
                val array = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    JSONArray()
                }
                array.put(entry)
                val trimmed = if (array.length() > MAX_QUEUE_SIZE) {
                    val start = array.length() - MAX_QUEUE_SIZE
                    JSONArray().apply {
                        for (i in start until array.length()) {
                            put(array.get(i))
                        }
                    }
                } else {
                    array
                }
                prefs.edit().putString(key, trimmed.toString()).apply()
            }
        }

        private fun drainQueue(context: Context, key: String): List<Map<String, Any?>> {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(key, "[]") ?: "[]"
                prefs.edit().remove(key).apply()
                val array = try {
                    JSONArray(raw)
                } catch (_: Exception) {
                    return emptyList()
                }
                val result = ArrayList<Map<String, Any?>>(array.length())
                for (i in 0 until array.length()) {
                    val obj = array.optJSONObject(i) ?: continue
                    val map = HashMap<String, Any?>()
                    val keys = obj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        map[k] = if (obj.isNull(k)) null else obj.get(k)
                    }
                    result.add(map)
                }
                return result
            }
        }

        private fun clearQueue(context: Context, key: String) {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                prefs.edit().remove(key).apply()
            }
        }
    }
}
