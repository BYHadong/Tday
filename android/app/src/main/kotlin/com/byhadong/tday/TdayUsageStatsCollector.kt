package com.byhadong.tday

import android.Manifest
import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import java.util.Locale

/**
 * Retroactively reads app foreground intervals, screen ON/OFF/unlock events,
 * and boot/shutdown transitions from Android's [UsageStatsManager].
 *
 * Requires the user-granted "Usage access" special permission and runs
 * completely without an always-on foreground polling service.
 */
object TdayUsageStatsCollector {

    private const val POWER_APP_ID = "android.system.power"
    private const val POWER_APP_LABEL = "Android 시스템"
    private const val MAX_OPEN_SESSION_MS = 4L * 60L * 60L * 1000L

    private val excludedPackages = setOf(
        "com.android.systemui",
        "com.sec.android.app.launcher",
        "com.google.android.apps.nexuslauncher",
        "com.miui.home",
        "com.android.launcher",
        "com.android.launcher3",
        "com.samsung.android.honeyboard",
        "com.google.android.inputmethod.latin",
        "com.android.permissioncontroller",
        "com.google.android.permissioncontroller",
        "android",
    )

    private val knownAppLabels = mapOf(
        "com.google.android.youtube" to "YouTube",
        "com.google.android.apps.youtube.music" to "YouTube Music",
        "com.spotify.music" to "Spotify",
        "com.iloen.melon" to "Melon",
        "com.kakao.talk" to "카카오톡",
        "com.nhn.android.search" to "네이버",
        "com.nhn.android.nmap" to "네이버 지도",
        "com.instagram.android" to "Instagram",
        "com.netflix.mediaclient" to "Netflix",
        "com.android.chrome" to "Chrome",
        "com.sec.android.app.sbrowser" to "삼성 인터넷",
        "com.google.android.gm" to "Gmail",
        "com.google.android.calendar" to "Google 캘린더",
        "com.google.android.apps.maps" to "Google 지도",
        "com.slack" to "Slack",
        "com.discord" to "Discord",
        "notion.id" to "Notion",
        "md.obsidian" to "Obsidian",
        "com.openai.chatgpt" to "ChatGPT",
        "com.samsung.android.calendar" to "삼성 캘린더",
        "com.samsung.android.app.notes" to "삼성 노트",
        "com.sec.android.app.music" to "삼성 뮤직",
        "com.coupang.mobile" to "쿠팡",
        "com.sampleapp" to "배달의민족",
        "viva.republica.toss" to "토스",
    )

    fun hasUsageAccess(context: Context): Boolean {
        return try {
            val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager
                ?: return false
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName,
                )
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName,
                )
            }
            if (mode == AppOpsManager.MODE_DEFAULT) {
                context.checkCallingOrSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) ==
                    PackageManager.PERMISSION_GRANTED
            } else {
                mode == AppOpsManager.MODE_ALLOWED
            }
        } catch (_: Exception) {
            false
        }
    }

    fun openUsageAccessSettings(context: Context): Boolean {
        return try {
            val packageIntent = Intent(
                Settings.ACTION_USAGE_ACCESS_SETTINGS,
                Uri.fromParts("package", context.packageName, null),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(packageIntent)
            true
        } catch (_: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(fallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    fun queryUsageSessions(
        context: Context,
        startUtcMs: Long,
        endUtcMs: Long,
    ): List<Map<String, Any?>> {
        if (endUtcMs <= startUtcMs) return emptyList()
        if (!hasUsageAccess(context)) return emptyList()
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            ?: return emptyList()
        val pm = context.packageManager
        val labelCache = HashMap<String, String>()
        val results = ArrayList<Map<String, Any?>>()
        val openStarts = HashMap<String, Long>()
        var currentForegroundPkg: String? = null

        fun closePackage(pkg: String, closeAtMs: Long) {
            val startedAt = openStarts.remove(pkg) ?: return
            if (closeAtMs <= startedAt) return
            if (pkg in excludedPackages) return
            val label = labelCache.getOrPut(pkg) { resolveAppLabel(pm, pkg) }
            results.add(
                mapOf(
                    "devicePlatform" to "android",
                    "kind" to "appUsage",
                    "appId" to pkg,
                    "appLabel" to label,
                    "detailTitle" to null,
                    "startedAtUtcMs" to startedAt,
                    "endedAtUtcMs" to closeAtMs,
                ),
            )
            if (currentForegroundPkg == pkg) {
                currentForegroundPkg = null
            }
        }

        fun recordPowerEvent(detail: String, ts: Long) {
            results.add(
                mapOf(
                    "devicePlatform" to "android",
                    "kind" to "powerState",
                    "appId" to POWER_APP_ID,
                    "appLabel" to POWER_APP_LABEL,
                    "detailTitle" to detail,
                    "startedAtUtcMs" to ts,
                    "endedAtUtcMs" to ts,
                ),
            )
        }

        return try {
            val events = usm.queryEvents(startUtcMs, endUtcMs) ?: return emptyList()
            val event = UsageEvents.Event()
            while (events.hasNextEvent()) {
                events.getNextEvent(event)
                val ts = event.timeStamp
                val pkg = event.packageName.orEmpty()
                when (event.eventType) {
                    UsageEvents.Event.ACTIVITY_RESUMED -> {
                        if (pkg.isEmpty() || pkg in excludedPackages) {
                            currentForegroundPkg?.let { closePackage(it, ts) }
                            continue
                        }
                        if (currentForegroundPkg != null && currentForegroundPkg != pkg) {
                            closePackage(currentForegroundPkg!!, ts)
                        }
                        if (!openStarts.containsKey(pkg)) {
                            openStarts[pkg] = ts
                        }
                        currentForegroundPkg = pkg
                    }
                    UsageEvents.Event.ACTIVITY_PAUSED,
                    UsageEvents.Event.ACTIVITY_STOPPED,
                    -> {
                        if (pkg.isNotEmpty()) {
                            closePackage(pkg, ts)
                        }
                    }
                    UsageEvents.Event.SCREEN_INTERACTIVE -> recordPowerEvent("화면 켜짐", ts)
                    UsageEvents.Event.SCREEN_NON_INTERACTIVE -> {
                        currentForegroundPkg?.let { closePackage(it, ts) }
                        recordPowerEvent("화면 꺼짐", ts)
                    }
                    UsageEvents.Event.KEYGUARD_HIDDEN -> recordPowerEvent("잠금 해제", ts)
                    UsageEvents.Event.DEVICE_STARTUP -> recordPowerEvent("휴대폰 켜짐", ts)
                    UsageEvents.Event.DEVICE_SHUTDOWN -> {
                        currentForegroundPkg?.let { closePackage(it, ts) }
                        recordPowerEvent("휴대폰 꺼짐", ts)
                    }
                }
            }
            for ((pkg, startedAt) in openStarts.entries.toList()) {
                val cappedEnd = minOf(endUtcMs, startedAt + MAX_OPEN_SESSION_MS)
                closePackage(pkg, cappedEnd)
            }
            results
        } catch (_: SecurityException) {
            emptyList()
        } catch (_: Exception) {
            emptyList()
        }
    }

    internal fun resolveAppLabel(pm: PackageManager, pkg: String): String {
        knownAppLabels[pkg]?.let { return it }
        try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getApplicationInfo(pkg, PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getApplicationInfo(pkg, 0)
            }
            val label = pm.getApplicationLabel(info).toString().trim()
            if (label.isNotEmpty() && label != pkg) return label
        } catch (_: PackageManager.NameNotFoundException) {
            // Expected on Android 11+ without QUERY_ALL_PACKAGES.
        } catch (_: Exception) {
            // Fall through to readable package suffix.
        }
        val tail = pkg.substringAfterLast('.').trim()
        if (tail.isEmpty()) return pkg
        return tail.replaceFirstChar { ch ->
            if (ch.isLowerCase()) ch.titlecase(Locale.getDefault()) else ch.toString()
        }
    }
}
