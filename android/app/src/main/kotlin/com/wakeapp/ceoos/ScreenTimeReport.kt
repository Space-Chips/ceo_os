package com.wakeapp.ceoos

import android.content.Context
import java.util.Calendar

/**
 * The screen-time figures the hub shows on Android: the foreground time of today, and
 * the daily average over the seven days before it.
 *
 * The home screens, WakeApp and the system surfaces are left out, so the figures count
 * what the user used. Days with no foreground time at all do not enter the average: a
 * day the usage system has no record of is not a day of zero use. The figures are read
 * from the usage events, which is too slow to repeat on every screen, so they are kept
 * for a few minutes. Call this off the main thread.
 */
object ScreenTimeReport {
    /** Today's total and the average of the days before it, in milliseconds. */
    class Figures(val todayMillis: Long, val averageDailyMillis: Long)

    private const val cacheMillis = 5 * 60_000L
    private const val averageDays = 7

    private var cachedAtMillis = 0L
    private var cachedDayStart = 0L
    private var cached: Figures? = null

    /**
     * The figures as of [nowMillis], or null when they cannot be read: without usage
     * access, or when the usage events fail. A null is shown as a dash, never as zero.
     */
    @Synchronized
    fun figures(context: Context, nowMillis: Long): Figures? {
        if (!AppUsageClock.hasAccess(context)) return null
        val todayStart = dayStart(nowMillis, daysAgo = 0)
        val known = cached
        if (known != null && todayStart == cachedDayStart && nowMillis - cachedAtMillis < cacheMillis) {
            return known
        }
        val computed = compute(context, nowMillis, todayStart) ?: return null
        cached = computed
        cachedAtMillis = nowMillis
        cachedDayStart = todayStart
        return computed
    }

    private fun compute(context: Context, nowMillis: Long, todayStart: Long): Figures? {
        // Settings is counted as use: it is an app the user opens, not a home screen.
        val home = SystemPackages.roles(context).home - SystemPackages.settingsPackage
        val today = countedMillis(context, todayStart, nowMillis, home) ?: return null

        var sum = 0L
        var days = 0
        for (daysAgo in 1..averageDays) {
            val millis = countedMillis(
                context,
                dayStart(nowMillis, daysAgo),
                dayStart(nowMillis, daysAgo - 1),
                home,
            ) ?: return null
            if (millis > 0L) {
                sum += millis
                days++
            }
        }
        return Figures(
            todayMillis = today,
            averageDailyMillis = if (days == 0) 0L else sum / days,
        )
    }

    /** The foreground time between [startMillis] and [endMillis], counting only what the user used. */
    private fun countedMillis(
        context: Context,
        startMillis: Long,
        endMillis: Long,
        home: Set<String>,
    ): Long? {
        val totals = AppUsageClock.scanEvents(context, startMillis, endMillis) ?: return null
        var sum = 0L
        for ((packageName, millis) in totals) {
            if (packageName == context.packageName) continue
            if (packageName in home || ModeResolver.isSystemSurface(packageName)) continue
            sum += millis
        }
        return sum
    }

    /** The local midnight [daysAgo] days before the day of [nowMillis]. Calendar arithmetic, so a daylight-saving change keeps the day whole. */
    private fun dayStart(nowMillis: Long, daysAgo: Int): Long = Calendar.getInstance().apply {
        timeInMillis = nowMillis
        add(Calendar.DAY_OF_YEAR, -daysAgo)
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis
}
