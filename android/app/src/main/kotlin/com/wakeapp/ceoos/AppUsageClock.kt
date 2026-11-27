package com.wakeapp.ceoos

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.os.Build
import android.os.Process
import java.util.Calendar

/**
 * Foreground time per app today, counted from the system's usage events.
 *
 * The events since local midnight are scanned at most every [recountIntervalMillis].
 * A session still open is counted up to the moment of the scan. Between two scans
 * the app in front is extended live, so a limit is reached within a few seconds of
 * being crossed, not at the next scan.
 */
object AppUsageClock {
    private const val recountIntervalMillis = 15_000L

    private var dayStartMillis = 0L
    private var countedAtMillis = 0L
    private var countedTotals: Map<String, Long> = emptyMap()
    private var lastForeground: String? = null
    private var foregroundSinceMillis = 0L

    /**
     * False when usage access is off. The events then come back empty, which would
     * read as "never used" and let every limit pass silently.
     */
    fun hasAccess(context: Context): Boolean {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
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
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /**
     * Foreground milliseconds per package since local midnight, as of [nowMillis].
     * [foreground] is the app in front right now. Null when usage access is missing,
     * so the caller keeps its last decision instead of reading a silent zero.
     */
    @Synchronized
    fun totalsMillis(context: Context, nowMillis: Long, foreground: String?): Map<String, Long>? {
        if (!hasAccess(context)) return null
        val startOfDay = startOfDay(nowMillis)
        if (startOfDay != dayStartMillis) {
            dayStartMillis = startOfDay
            countedAtMillis = 0L
            countedTotals = emptyMap()
        }
        if (foreground != lastForeground) {
            lastForeground = foreground
            foregroundSinceMillis = nowMillis
        }
        if (nowMillis - countedAtMillis >= recountIntervalMillis) {
            countedTotals = scanEvents(context, startOfDay, nowMillis) ?: return null
            countedAtMillis = nowMillis
        }
        val totals = HashMap(countedTotals)
        if (foreground != null) {
            // Time since the last scan, or since the app came to the front if that is later.
            val liveFrom = maxOf(countedAtMillis, foregroundSinceMillis, startOfDay)
            totals[foreground] = (totals[foreground] ?: 0L) + (nowMillis - liveFrom).coerceAtLeast(0L)
        }
        return totals
    }

    /**
     * Sums the foreground sessions since [startMillis]. A session opens at a resume
     * event and closes at the matching pause. A pause with no resume before it means
     * the session began before midnight, so it counts from [startMillis].
     *
     * An app in front with no event yet is not counted from midnight: its resume can
     * still be on its way into the log, and a whole day charged to an app opened
     * seconds ago would block it on the spot. The live extension in [totalsMillis]
     * counts it from the moment it was seen in front.
     */
    // Keeps no state of its own: the screen-time figures call it for past days too.
    @Suppress("DEPRECATION")
    internal fun scanEvents(
        context: Context,
        startMillis: Long,
        nowMillis: Long,
    ): Map<String, Long>? = try {
        val usageStats = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        // The per-activity events exist from Android 10; before that the same meaning
        // comes from the per-app foreground events.
        val resumedType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            UsageEvents.Event.ACTIVITY_RESUMED
        } else {
            UsageEvents.Event.MOVE_TO_FOREGROUND
        }
        val pausedType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            UsageEvents.Event.ACTIVITY_PAUSED
        } else {
            UsageEvents.Event.MOVE_TO_BACKGROUND
        }
        val events = usageStats.queryEvents(startMillis, nowMillis)
        val event = UsageEvents.Event()
        val openCount = HashMap<String, Int>()
        val openedAt = HashMap<String, Long>()
        val totals = HashMap<String, Long>()
        val startedBeforeMidnight = HashSet<String>()
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val pkg = event.packageName ?: continue
            val at = event.timeStamp
            val depth = openCount[pkg] ?: 0
            when (event.eventType) {
                resumedType -> {
                    if (depth == 0) openedAt[pkg] = at
                    openCount[pkg] = depth + 1
                }
                pausedType -> {
                    if (depth > 1) {
                        openCount[pkg] = depth - 1
                    } else if (depth == 1) {
                        openCount[pkg] = 0
                        val since = openedAt[pkg] ?: startMillis
                        totals[pkg] = (totals[pkg] ?: 0L) + (at - since).coerceAtLeast(0L)
                    } else if (startedBeforeMidnight.add(pkg)) {
                        totals[pkg] = (totals[pkg] ?: 0L) + (at - startMillis).coerceAtLeast(0L)
                    }
                }
            }
        }
        for ((pkg, depth) in openCount) {
            if (depth > 0) {
                val since = openedAt[pkg] ?: startMillis
                totals[pkg] = (totals[pkg] ?: 0L) + (nowMillis - since).coerceAtLeast(0L)
            }
        }
        totals
    } catch (_: Exception) {
        null
    }

    private fun startOfDay(nowMillis: Long): Long = Calendar.getInstance().apply {
        timeInMillis = nowMillis
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis
}
