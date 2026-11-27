package com.wakeapp.ceoos

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import java.util.Locale

/**
 * Notifications the blocking engine posts itself, all on the "blocking" channel:
 * the protection cut and the daily limits.
 *
 * The texts follow the language the app sent (see "syncScreenTimeLanguage" in
 * MainActivity), not the device's own language, which can differ from it.
 */
object BlockingNotifications {
    private const val prefsName = "FlutterSharedPreferences"
    private const val channelId = "blocking"
    private const val languageKey = "screen_time_language"
    private const val sentNoticesKey = "classic_limit_sent_notices"
    private const val protectionCutId = 4101
    private const val limitNotificationBaseId = 4200
    // A power of two, so the hash can be masked into a range of ids.
    private const val limitNotificationSpan = 1024

    fun saveLanguage(context: Context, code: String?) {
        prefs(context).edit()
            .putString(languageKey, code?.trim()?.lowercase(Locale.ROOT).orEmpty())
            .apply()
    }

    fun showProtectionCut(context: Context) {
        post(context, protectionCutId, protectionCutText(context))
    }

    /**
     * Posts [text] for the stage [stage] of the limit [limitKey] ("warn" or "reached"),
     * unless that stage already went out today. Both stages of a limit share one
     * notification id, so "reached" replaces "warn" instead of stacking under it. The
     * record is kept in preferences, so a restarted service does not repeat it.
     */
    fun postLimitNotice(
        context: Context,
        dayKey: String,
        limitKey: String,
        stage: String,
        text: String,
    ) {
        val store = prefs(context)
        val sent = store.getStringSet(sentNoticesKey, emptySet()).orEmpty()
        val entry = "$dayKey|$stage|$limitKey"
        if (entry in sent) return
        // Records of earlier days are dropped here, so the set never grows past one day.
        val kept = sent.filterTo(HashSet()) { it.startsWith("$dayKey|") }
        store.edit().putStringSet(sentNoticesKey, kept + entry).apply()
        post(
            context,
            limitNotificationBaseId + (limitKey.hashCode() and (limitNotificationSpan - 1)),
            text,
        )
    }

    private fun protectionCutText(context: Context): String =
        if (isFrench(context)) {
            "La protection est coupée : Blackout ne bloque plus rien."
        } else {
            "Protection is off: Blackout is not blocking anything."
        }

    fun limitWarningText(context: Context, label: String, minutesLeft: Int): String =
        if (isFrench(context)) {
            "Plus que $minutesLeft min sur $label."
        } else {
            "$minutesLeft min left on $label."
        }

    fun limitReachedText(context: Context, label: String): String =
        if (isFrench(context)) {
            "Limite atteinte sur $label."
        } else {
            "Limit reached on $label."
        }

    /** The name of a category key in the app's language, as the picker shows it. */
    fun categoryLabel(context: Context, key: String): String {
        val french = isFrench(context)
        return when (key) {
            "social" -> if (french) "Réseaux sociaux" else "Social networks"
            "game" -> if (french) "Jeux" else "Games"
            "video" -> if (french) "Vidéo" else "Video"
            "audio" -> "Audio"
            "news" -> if (french) "Actualités" else "News"
            "productivity" -> if (french) "Productivité" else "Productivity"
            else -> key
        }
    }

    /** The language the app sent. English until it says otherwise: the device language is not a fallback here. */
    fun isFrench(context: Context): Boolean =
        prefs(context).getString(languageKey, null)?.startsWith("fr") == true

    private fun prefs(context: Context) =
        context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    private fun post(context: Context, id: Int, text: String) {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel(
                channelId,
                context.getString(R.string.blocking_channel_name),
                NotificationManager.IMPORTANCE_HIGH,
            ),
        )
        val openApp = context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launch ->
            PendingIntent.getActivity(
                context,
                0,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val notification = Notification.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_stat_wakeapp)
            .setContentTitle(context.getString(R.string.app_name))
            .setContentText(text)
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .build()
        manager.notify(id, notification)
    }
}
