package com.wakeapp.ceoos

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

data class BlockPolicyState(
    val blackoutEnabled: Boolean,
    val classicEnabled: Boolean,
    val classicPauseEnabled: Boolean,
    val classicBlockedPackages: Set<String>,
    val classicPauseBlockedPackages: Set<String>,
    val exceededPackages: Set<String>,
    val exceededDomains: Set<String>,
    val blockedPackages: Set<String>,
    val blockedDomains: Set<String>,
    val blackoutAllowedPackages: Set<String>,
    val homePackages: Set<String>,
    val wakePackageName: String,
    val adultShieldEnabled: Boolean = false,
    // When the running Blackout ends, 0 when none runs or it has no end. The service
    // reads the policy again at that instant.
    val blackoutEndsAtMillis: Long = 0L,
)

object BlockPolicyRepository {
    private const val prefsName = "FlutterSharedPreferences"
    private const val classicBlockListKey = "classic_block_list"
    private const val classicPauseBlockListKey = "classic_pause_block_list"
    private const val dailyLimitConfigKey = "classic_daily_limit_config"
    private const val exceededPackagesKey = "classic_daily_limit_exceeded_packages"
    private const val exceededWebsitesKey = "classic_daily_limit_exceeded_websites"
    private const val websiteUsageDayKeyPref = "classic_daily_limit_website_usage_day"
    private const val websiteUsageMillisKeyPref = "classic_daily_limit_website_usage_millis"
    private const val blackoutAllowedPackagesKey = "blackout_allowed_packages"
    private const val ceoEndsAtKey = "ceo_shield_ends_at"
    private const val adultShieldActiveKey = "adult_shield_active"
    private const val minuteMillis = 60_000L
    // A limit's "almost reached" notice goes out when this little time is left.
    private const val warnBeforeLimitMillis = 5 * minuteMillis

    @Volatile
    private var lastTrackedPackageName: String? = null

    @Volatile
    private var lastTrackedDomain: String? = null

    @Volatile
    private var lastTrackedAtMillis: Long = 0L

    fun getBlockedPackages(context: Context): Set<String> {
        return readState(context).blockedPackages
    }

    /** Apps, categories and websites Classic blocks outside any pause. */
    fun updateClassicShieldConfig(
        context: Context,
        packages: List<String>,
        websites: List<String>,
        categories: List<String> = emptyList(),
    ) {
        writeBlockList(context, classicBlockListKey, packages, categories, websites)
    }

    fun updateClassicPauseConfig(
        context: Context,
        packages: List<String>,
        websites: List<String>,
        categories: List<String> = emptyList(),
    ) {
        writeBlockList(context, classicPauseBlockListKey, packages, categories, websites)
    }

    private fun writeBlockList(
        context: Context,
        key: String,
        packages: List<String>,
        categories: List<String>,
        websites: List<String>,
    ) {
        val payload = JSONObject().apply {
            put("blocked_package_names", JSONArray(packages))
            put("blocked_categories", JSONArray(categories))
            put("blocked_websites", JSONArray(websites))
        }
        prefs(context).edit()
            .putString(key, payload.toString())
            .apply()
    }

    fun setAdultShieldActive(context: Context, active: Boolean) {
        prefs(context).edit().putBoolean(adultShieldActiveKey, active).apply()
    }

    fun updateBlackoutAllowlist(
        context: Context,
        packages: List<String>,
    ) {
        val payload = JSONArray()
        packages.map { it.trim() }.filter { it.isNotEmpty() }.forEach(payload::put)
        prefs(context).edit()
            .putString(blackoutAllowedPackagesKey, payload.toString())
            .apply()
    }

    fun setClassicShieldActive(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean("classic_shield_active", enabled).apply()
    }

    /**
     * Arms Blackout until [endsAtMillis]. [readState] stops counting the shield
     * at that instant, so the session ends on time even if nothing reopens the app.
     */
    fun startCeoShield(context: Context, endsAtMillis: Long) {
        prefs(context).edit()
            .putBoolean("ceo_shield_active", true)
            .putLong(ceoEndsAtKey, endsAtMillis)
            .apply()
    }

    fun stopShielding(context: Context) {
        prefs(context).edit()
            .putBoolean("ceo_shield_active", false)
            .remove(ceoEndsAtKey)
            .apply()
    }

    fun readState(context: Context): BlockPolicyState {
        val preferences = prefs(context)
        val roles = SystemPackages.roles(context)
        // A session armed before its end was stored has no end and keeps the old
        // behaviour: it lasts until the app stops it.
        val blackoutEndsAt = preferences.getLong(ceoEndsAtKey, 0L)
        val blackoutEnabled = preferences.getBoolean("ceo_shield_active", false) &&
            (blackoutEndsAt == 0L || System.currentTimeMillis() < blackoutEndsAt)
        val classicEnabled = preferences.getBoolean("classic_shield_active", false)
        val classicPauseEnabled = preferences.getBoolean("classic_pause_shield_active", false)

        val classicList = preferences.getString(classicBlockListKey, null)
        val classicPauseList = preferences.getString(classicPauseBlockListKey, null)
        val classicBlockedPackages = blockedPackagesOf(context, classicList)
        val classicBlockedDomains = parseDomainArray(classicList, "blocked_websites")
        val classicPauseBlockedPackages = blockedPackagesOf(context, classicPauseList)
        val classicPauseBlockedDomains = parseDomainArray(classicPauseList, "blocked_websites")
        val exceededPackages = parseStringArray(
            preferences.getString(exceededPackagesKey, null),
        )
        val exceededDomains = parseNormalizedJSONArray(
            preferences.getString(exceededWebsitesKey, null),
        )

        val blockedPackages = linkedSetOf<String>().apply {
            if (classicEnabled) addAll(classicBlockedPackages)
            if (classicPauseEnabled) addAll(classicPauseBlockedPackages)
            addAll(exceededPackages)
        }
        val blockedDomains = linkedSetOf<String>().apply {
            if (classicEnabled) addAll(classicBlockedDomains)
            if (classicPauseEnabled) addAll(classicPauseBlockedDomains)
            addAll(exceededDomains)
        }

        return BlockPolicyState(
            blackoutEnabled = blackoutEnabled,
            classicEnabled = classicEnabled,
            classicPauseEnabled = classicPauseEnabled,
            classicBlockedPackages = classicBlockedPackages,
            classicPauseBlockedPackages = classicPauseBlockedPackages,
            exceededPackages = exceededPackages,
            exceededDomains = exceededDomains,
            blockedPackages = blockedPackages,
            blockedDomains = blockedDomains,
            blackoutAllowedPackages = roles.essential +
                parseNormalizedJSONArray(preferences.getString(blackoutAllowedPackagesKey, null)),
            homePackages = roles.home,
            wakePackageName = context.packageName,
            adultShieldEnabled = preferences.getBoolean(adultShieldActiveKey, false),
            blackoutEndsAtMillis = if (blackoutEnabled) blackoutEndsAt else 0L,
        )
    }

    /** Milliseconds each limited website has been in front today, as last counted. */
    fun websiteUsageToday(context: Context): Map<String, Long> {
        val preferences = prefs(context)
        if (preferences.getString(websiteUsageDayKeyPref, null) != currentDayKey(System.currentTimeMillis())) {
            return emptyMap()
        }
        return readWebsiteUsage(preferences)
    }

    /**
     * Brings the daily limits up to date: the time each website and app has been
     * in front today, and the ones over their limit. Runs on a background thread,
     * once per evaluation of the screen (see BlockingAccessibilityService).
     */
    fun refreshDailyLimitState(
        context: Context,
        snapshot: ForegroundSnapshot,
    ) {
        val preferences = prefs(context)
        val packageLimitConfig = readDailyLimitConfig(preferences, "package_limits")
        val categoryLimitConfig = readDailyLimitConfig(preferences, "category_limits")
        val websiteLimitConfig = readDailyLimitConfig(preferences, "website_limits")
        val now = System.currentTimeMillis()
        if (packageLimitConfig.isEmpty() && categoryLimitConfig.isEmpty() && websiteLimitConfig.isEmpty()) {
            preferences.edit()
                .putString(exceededPackagesKey, JSONArray().toString())
                .putString(exceededWebsitesKey, JSONArray().toString())
                .apply()
            lastTrackedPackageName = snapshot.packageName
            lastTrackedDomain = snapshot.detectedBrowserUrl
            lastTrackedAtMillis = now
            return
        }

        val todayKey = currentDayKey(now)
        val persistedDayKey = preferences.getString(websiteUsageDayKeyPref, null)
        // A new day starts with no decision carried over, for the apps as for the sites.
        if (persistedDayKey != todayKey) {
            preferences.edit()
                .putString(websiteUsageDayKeyPref, todayKey)
                .putString(websiteUsageMillisKeyPref, JSONObject().toString())
                .putString(exceededWebsitesKey, JSONArray().toString())
                .putString(exceededPackagesKey, JSONArray().toString())
                .apply()
        }

        val websiteUsage = readWebsiteUsage(preferences)
        val previousPackage = lastTrackedPackageName
        val previousDomain = lastTrackedDomain
        if (
            previousPackage != null &&
            previousDomain != null &&
            previousPackage == snapshot.packageName &&
            ForegroundAppDetector.isBrowserPackage(previousPackage) &&
            websiteLimitConfig.isNotEmpty()
        ) {
            val matched = matchingConfiguredDomain(previousDomain, websiteLimitConfig.keys)
            if (matched != null && lastTrackedAtMillis > 0L) {
                val elapsed = (now - lastTrackedAtMillis).coerceIn(0L, 60_000L)
                if (elapsed > 0L) {
                    websiteUsage[matched] = (websiteUsage[matched] ?: 0L) + elapsed
                }
            }
        }

        val appUsage = if (packageLimitConfig.isEmpty() && categoryLimitConfig.isEmpty()) {
            emptyMap<String, Long>()
        } else {
            AppUsageClock.totalsMillis(context, now, snapshot.packageName)
        }
        // Without usage access no time can be counted: the decision kept from earlier
        // today stands, but only for the apps a limit still covers. Deleting a limit
        // releases its app at once, rather than leaving it blocked until midnight.
        val exceededPackages = if (appUsage == null) {
            val covered = coveredPackages(context, packageLimitConfig, categoryLimitConfig)
            parseStringArray(preferences.getString(exceededPackagesKey, null)).intersect(covered)
        } else {
            exceededPackagesFor(context, todayKey, packageLimitConfig, categoryLimitConfig, appUsage)
        }

        val exceededDomains = linkedSetOf<String>()
        websiteLimitConfig.forEach { (domain, limitMinutes) ->
            val used = websiteUsage[domain] ?: 0L
            val limitMillis = limitMinutes * minuteMillis
            announceLimitProgress(context, todayKey, "website:$domain", { domain }, used, limitMillis)
            if (used >= limitMillis) {
                exceededDomains.add(domain)
            }
        }

        persistWebsiteUsage(preferences, websiteUsage, todayKey)
        persistExceededDailyLimits(preferences, exceededPackages, exceededDomains)

        lastTrackedPackageName = snapshot.packageName
        lastTrackedDomain = snapshot.detectedBrowserUrl
        lastTrackedAtMillis = now
    }

    /** Every app a limit covers: the apps named, and the apps of each category named. */
    private fun coveredPackages(
        context: Context,
        packageLimits: Map<String, Int>,
        categoryLimits: Map<String, Int>,
    ): Set<String> = packageLimits.keys + SystemPackages.packagesInCategories(context, categoryLimits.keys)

    /**
     * The packages blocked for today: every app over its own limit, and every app of a
     * category whose combined time is over the category's limit.
     */
    private fun exceededPackagesFor(
        context: Context,
        todayKey: String,
        packageLimits: Map<String, Int>,
        categoryLimits: Map<String, Int>,
        usage: Map<String, Long>,
    ): Set<String> {
        val exceeded = linkedSetOf<String>()
        packageLimits.forEach { (packageName, limitMinutes) ->
            val used = usage[packageName] ?: 0L
            val limitMillis = limitMinutes * minuteMillis
            announceLimitProgress(context, todayKey, "app:$packageName", { appLabel(context, packageName) }, used, limitMillis)
            if (used >= limitMillis) {
                exceeded.add(packageName)
            }
        }
        categoryLimits.forEach { (key, limitMinutes) ->
            val members = SystemPackages.packagesInCategories(context, listOf(key))
            val used = members.sumOf { usage[it] ?: 0L }
            val limitMillis = limitMinutes * minuteMillis
            announceLimitProgress(
                context,
                todayKey,
                "category:$key",
                { BlockingNotifications.categoryLabel(context, key) },
                used,
                limitMillis,
            )
            if (used >= limitMillis) {
                exceeded.addAll(members)
            }
        }
        return exceeded
    }

    /**
     * Posts the "almost reached" notice once the time left is down to
     * [warnBeforeLimitMillis], and the "reached" one once the limit is passed. Each
     * goes out at most once a day, see [BlockingNotifications.postLimitNotice].
     * The label is read only when a notice is due.
     */
    private fun announceLimitProgress(
        context: Context,
        todayKey: String,
        noticeKey: String,
        label: () -> String,
        usedMillis: Long,
        limitMillis: Long,
    ) {
        val remaining = limitMillis - usedMillis
        if (remaining <= 0L) {
            BlockingNotifications.postLimitNotice(
                context,
                todayKey,
                noticeKey,
                "reached",
                BlockingNotifications.limitReachedText(context, label()),
            )
        } else if (remaining <= warnBeforeLimitMillis) {
            val minutesLeft = ((remaining + minuteMillis - 1) / minuteMillis).toInt()
            BlockingNotifications.postLimitNotice(
                context,
                todayKey,
                noticeKey,
                "warn",
                BlockingNotifications.limitWarningText(context, label(), minutesLeft),
            )
        }
    }

    private fun appLabel(context: Context, packageName: String): String = try {
        val packageManager = context.packageManager
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(packageName, 0)).toString()
    } catch (_: Exception) {
        packageName.substringAfterLast('.')
    }

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    /** The packages a block list names, plus every launchable app in the categories it names. */
    private fun blockedPackagesOf(context: Context, rawJson: String?): Set<String> =
        parseJsonStrings(rawJson, "blocked_package_names") +
            SystemPackages.packagesInCategories(context, parseJsonStrings(rawJson, "blocked_categories"))

    private fun parseJsonStrings(rawJson: String?, key: String): Set<String> {
        if (rawJson.isNullOrBlank()) return emptySet()
        return try {
            val json = JSONObject(rawJson)
            val array = json.optJSONArray(key) ?: return emptySet()
            buildSet {
                for (index in 0 until array.length()) {
                    val value = array.optString(index).trim()
                    if (value.isNotEmpty()) add(value)
                }
            }
        } catch (_: Exception) {
            emptySet()
        }
    }

    private fun parseDomainArray(rawJson: String?, key: String): Set<String> {
        if (rawJson.isNullOrBlank()) return emptySet()
        return try {
            val json = JSONObject(rawJson)
            val array = json.optJSONArray(key) ?: return emptySet()
            buildSet {
                for (index in 0 until array.length()) {
                    BrowserBlockCoordinator.normalizeDomainToken(array.optString(index))?.let(::add)
                }
            }
        } catch (_: Exception) {
            emptySet()
        }
    }

    private fun parseStringArray(rawJson: String?): Set<String> {
        if (rawJson.isNullOrBlank()) return emptySet()
        return try {
            val array = JSONArray(rawJson)
            buildSet {
                for (index in 0 until array.length()) {
                    val value = array.optString(index).trim()
                    if (value.isNotEmpty()) add(value)
                }
            }
        } catch (_: Exception) {
            emptySet()
        }
    }

    private fun parseNormalizedJSONArray(rawJson: String?): Set<String> {
        if (rawJson.isNullOrBlank()) return emptySet()
        return try {
            val array = JSONArray(rawJson)
            buildSet {
                for (index in 0 until array.length()) {
                    BrowserBlockCoordinator.normalizeDomainToken(array.optString(index))?.let(::add)
                }
            }
        } catch (_: Exception) {
            emptySet()
        }
    }

    private fun readDailyLimitConfig(
        preferences: SharedPreferences,
        key: String,
    ): Map<String, Int> {
        val rawJson = preferences.getString(dailyLimitConfigKey, null).orEmpty()
        if (rawJson.isEmpty()) return emptyMap()
        return try {
            val json = JSONObject(rawJson)
            val objectValue = json.optJSONObject(key) ?: return emptyMap()
            buildMap {
                val keys = objectValue.keys()
                while (keys.hasNext()) {
                    val rawKey = keys.next()
                    val normalizedKey = if (key == "website_limits") {
                        BrowserBlockCoordinator.normalizeDomainToken(rawKey)
                    } else {
                        rawKey.trim().ifEmpty { null }
                    } ?: continue
                    val minutes = objectValue.optInt(rawKey, 0)
                    if (minutes > 0) {
                        put(normalizedKey, minutes)
                    }
                }
            }
        } catch (_: Exception) {
            emptyMap()
        }
    }

    private fun readWebsiteUsage(
        preferences: SharedPreferences,
    ): MutableMap<String, Long> {
        val raw = preferences.getString(websiteUsageMillisKeyPref, null).orEmpty()
        if (raw.isEmpty()) return mutableMapOf()
        return try {
            val objectValue = JSONObject(raw)
            buildMap<String, Long> {
                val keys = objectValue.keys()
                while (keys.hasNext()) {
                    val key = keys.next()
                    val normalized = BrowserBlockCoordinator.normalizeDomainToken(key) ?: continue
                    val millis = objectValue.optLong(key, 0L)
                    if (millis > 0L) {
                        put(normalized, millis)
                    }
                }
            }.toMutableMap()
        } catch (_: Exception) {
            mutableMapOf()
        }
    }

    private fun persistWebsiteUsage(
        preferences: SharedPreferences,
        usage: Map<String, Long>,
        dayKey: String,
    ) {
        val payload = JSONObject()
        usage.forEach { (domain, millis) -> payload.put(domain, millis) }
        preferences.edit()
            .putString(websiteUsageDayKeyPref, dayKey)
            .putString(websiteUsageMillisKeyPref, payload.toString())
            .apply()
    }

    private fun persistExceededDailyLimits(
        preferences: SharedPreferences,
        exceededPackages: Set<String>,
        exceededDomains: Set<String>,
    ) {
        val packageArray = JSONArray()
        exceededPackages.forEach(packageArray::put)
        val domainArray = JSONArray()
        exceededDomains.forEach(domainArray::put)
        preferences.edit()
            .putString(exceededPackagesKey, packageArray.toString())
            .putString(exceededWebsitesKey, domainArray.toString())
            .putBoolean(
                "classic_daily_limit_active",
                exceededPackages.isNotEmpty() || exceededDomains.isNotEmpty(),
            )
            .apply()
    }

    private fun currentDayKey(nowMillis: Long): String {
        val calendar = Calendar.getInstance().apply {
            timeInMillis = nowMillis
        }
        return String.format(
            Locale.US,
            "%04d-%03d",
            calendar.get(Calendar.YEAR),
            calendar.get(Calendar.DAY_OF_YEAR),
        )
    }

    private fun matchingConfiguredDomain(
        currentDomain: String,
        candidates: Set<String>,
    ): String? {
        return candidates
            .filter {
                currentDomain == it || currentDomain.endsWith(".$it")
            }
            .maxByOrNull { it.length }
    }
}
