package com.wakeapp.ceoos

import android.content.Context
import org.json.JSONObject

/**
 * Stores the daily limits Dart sends. Each entry goes under the key its kind is
 * read from: apps by package name, websites by domain, categories by category key.
 * The same selector keeps the smallest limit sent for it.
 */
object ClassicDailyLimitTracker {
    private const val prefsName = "FlutterSharedPreferences"
    private const val configStorageKey = "classic_daily_limit_config"

    private val configKeyByKind = mapOf(
        "app" to "package_limits",
        "website" to "website_limits",
        "category" to "category_limits",
    )

    fun syncDailyLimits(context: Context, rawEntries: List<Map<String, Any?>>) {
        val limitsByConfigKey = configKeyByKind.values.associateWith { linkedMapOf<String, Int>() }
        rawEntries.forEach { raw ->
            val selector = (raw["selector"] as? String)?.trim().orEmpty()
            val limitMinutes = (raw["limitMinutes"] as? Number)?.toInt() ?: 0
            val kind = raw["kind"] as? String ?: return@forEach
            val configKey = configKeyByKind[kind] ?: return@forEach
            if (selector.isEmpty() || limitMinutes <= 0) return@forEach
            val limits = limitsByConfigKey.getValue(configKey)
            val existing = limits[selector]
            if (existing == null || existing > limitMinutes) {
                limits[selector] = limitMinutes
            }
        }

        val payload = JSONObject()
        limitsByConfigKey.forEach { (configKey, limits) ->
            val limitsJson = JSONObject()
            limits.forEach { (selector, minutes) -> limitsJson.put(selector, minutes) }
            payload.put(configKey, limitsJson)
        }
        context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            .edit()
            .putString(configStorageKey, payload.toString())
            .apply()
        // A limit that was removed releases its app now, not at the next pass of the watchdog.
        BlockingAccessibilityService.requestImmediateEvaluation()
    }
}
