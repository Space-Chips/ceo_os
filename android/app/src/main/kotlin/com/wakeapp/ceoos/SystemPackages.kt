package com.wakeapp.ceoos

import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Build
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.Telephony
import android.telecom.InCallService
import android.telecom.TelecomManager

/**
 * Packages that play a role on this device, found through the system intents
 * they answer rather than through their names, so OEM apps are recognised too.
 *
 * PackageManager queries are too slow to repeat on every accessibility event,
 * so the results are kept in memory and only dropped when a package or the next
 * alarm changes (see [SystemPackageChangeReceiver]).
 */
object SystemPackages {
    class Roles(
        /** The launchers: the apps that answer the home screen. */
        val home: Set<String>,
        /** The default dialer and the dialer the system uses for calls. */
        val dialer: Set<String>,
        /** The apps that keep working during Blackout. */
        val essential: Set<String>,
    )

    /** Launchable packages by the category key they fall in (see [categoryKey]). */
    private class CategoryIndex(val packagesByCategory: Map<String, Set<String>>)

    // Platform call packages. No intent identifies them, so they are named; a
    // name that is not installed simply matches nothing.
    private val callPackageNames = setOf("com.android.phone", "com.android.server.telecom")

    // No intent identifies Settings reliably across OEMs. The picker, the categories and
    // the block rule all leave it out, so the name is kept here once.
    const val settingsPackage = "com.android.settings"

    /** The category keys the picker offers, and the ones the usage read reports. */
    val categoryKeys = listOf("social", "game", "video", "audio", "news", "productivity")

    @Volatile
    private var cached: Roles? = null

    @Volatile
    private var categories: CategoryIndex? = null

    fun roles(context: Context): Roles {
        cached?.let { return it }
        return resolve(context).also { cached = it }
    }

    /** The apps the picker never offers: WakeApp, the launchers, the dialer and Settings. */
    fun pickerExcluded(context: Context): Set<String> {
        val roles = roles(context)
        return roles.home + roles.dialer + settingsPackage + context.packageName
    }

    /**
     * The launchable apps in the categories [keys], minus what a category never
     * blocks: the roles Blackout keeps, and Settings.
     */
    fun packagesInCategories(context: Context, keys: Collection<String>): Set<String> {
        if (keys.isEmpty()) return emptySet()
        val index = categoryIndex(context)
        val packages = linkedSetOf<String>()
        keys.forEach { key ->
            index.packagesByCategory[key]?.let { packages.addAll(it) }
        }
        packages.removeAll(roles(context).essential + settingsPackage)
        return packages
    }

    /**
     * The category key an app is blocked by, or null for an app no category covers.
     * The keys are the ones the picker offers and Dart sends.
     */
    fun categoryKey(info: ApplicationInfo): String? = when {
        info.category == ApplicationInfo.CATEGORY_SOCIAL -> "social"
        info.category == ApplicationInfo.CATEGORY_GAME ||
            (info.flags and ApplicationInfo.FLAG_IS_GAME) != 0 -> "game"
        info.category == ApplicationInfo.CATEGORY_VIDEO -> "video"
        info.category == ApplicationInfo.CATEGORY_AUDIO -> "audio"
        info.category == ApplicationInfo.CATEGORY_NEWS -> "news"
        info.category == ApplicationInfo.CATEGORY_PRODUCTIVITY -> "productivity"
        else -> null
    }

    fun invalidate() {
        cached = null
        categories = null
    }

    private fun categoryIndex(context: Context): CategoryIndex =
        categories ?: resolveCategories(context).also { categories = it }

    private fun resolveCategories(context: Context): CategoryIndex {
        val byCategory = linkedMapOf<String, MutableSet<String>>()
        launchableApps(context).forEach { info ->
            val key = categoryKey(info) ?: return@forEach
            byCategory.getOrPut(key) { linkedSetOf() }.add(info.packageName)
        }
        return CategoryIndex(byCategory)
    }

    private fun launchableApps(context: Context): List<ApplicationInfo> = try {
        context.packageManager.queryIntentActivities(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER),
            0,
        ).mapNotNull { it.activityInfo?.applicationInfo }
    } catch (_: Exception) {
        emptyList()
    }

    private fun resolve(context: Context): Roles {
        val home = activityPackages(
            context,
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
        )
        val dialer = telecomPackages(context)
        val essential = linkedSetOf<String>()
        essential.add(context.packageName)
        essential.addAll(home)
        essential.addAll(callPackageNames)
        essential.addAll(dialer)
        essential.addAll(smsPackages(context))
        essential.addAll(servicePackages(context, Intent(InCallService.SERVICE_INTERFACE)))
        essential.addAll(activityPackages(context, Intent(AlarmClock.ACTION_SHOW_ALARMS)))
        nextAlarmOwner(context)?.let(essential::add)
        essential.addAll(
            activityPackages(
                context,
                Intent(Intent.ACTION_INSERT).setData(CalendarContract.Events.CONTENT_URI),
            ),
        )
        return Roles(home = home, dialer = dialer, essential = essential)
    }

    private fun activityPackages(context: Context, intent: Intent): Set<String> = try {
        context.packageManager.queryIntentActivities(intent, 0)
            .mapNotNullTo(linkedSetOf<String>()) { info ->
                info.activityInfo?.packageName?.trim()?.takeIf { it.isNotEmpty() }
            }
    } catch (_: Exception) {
        emptySet()
    }

    private fun servicePackages(context: Context, intent: Intent): Set<String> = try {
        context.packageManager.queryIntentServices(intent, 0)
            .mapNotNullTo(linkedSetOf<String>()) { info ->
                info.serviceInfo?.packageName?.trim()?.takeIf { it.isNotEmpty() }
            }
    } catch (_: Exception) {
        emptySet()
    }

    private fun telecomPackages(context: Context): Set<String> = try {
        val telecom = context.getSystemService(TelecomManager::class.java)
        val packages = linkedSetOf<String>()
        telecom?.defaultDialerPackage?.let { packages.add(it) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            telecom?.systemDialerPackage?.let { packages.add(it) }
        }
        packages
    } catch (_: Exception) {
        emptySet()
    }

    // The app that set the next alarm rings it, whichever clock app that is.
    // Asked by owner rather than by the intents an app answers: messaging and
    // VoIP apps also answer "send an SMS" or "dial", and the Google app can
    // answer "set an alarm", which would open the web during Blackout.
    private fun nextAlarmOwner(context: Context): String? = try {
        context.getSystemService(AlarmManager::class.java)
            ?.nextAlarmClock
            ?.showIntent
            ?.creatorPackage
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
    } catch (_: Exception) {
        null
    }

    private fun smsPackages(context: Context): Set<String> = try {
        setOfNotNull(Telephony.Sms.getDefaultSmsPackage(context)?.trim()?.takeIf { it.isNotEmpty() })
    } catch (_: Exception) {
        emptySet()
    }
}
