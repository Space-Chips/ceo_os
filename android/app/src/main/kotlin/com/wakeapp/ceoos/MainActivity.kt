package com.wakeapp.ceoos

import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executors

open class MainActivity : FlutterActivity() {
    // Usage queries scan the day's events, which is too slow for the main thread.
    private val usageReader = Executors.newSingleThreadExecutor()

    // The picker's listing and icons are read here, apart from the usage queries: a
    // slow scan of the day's events must not hold the picker back.
    private val appListReader = Executors.newSingleThreadExecutor()

    private fun isAccessibilityServiceEnabled(): Boolean {
        val expected = ComponentName(this, BlockingAccessibilityService::class.java).flattenToString()
        val enabled = Settings.Secure.getString(
            contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
        ) ?: return false
        return enabled.split(':').any { it.equals(expected, ignoreCase = true) }
    }

    /**
     * Protection is on only when the service is ticked in Settings and connected.
     * A ticked switch whose service never bound blocks nothing, so it must not
     * count as granted, and Blackout must not start on that basis.
     */
    private fun isProtectionActive(): Boolean {
        return isAccessibilityServiceEnabled() && BlockingAccessibilityService.isConnected
    }

    private fun protectionStatus(): String {
        return if (isProtectionActive()) "approved" else "denied"
    }

    /**
     * The two halves of "protection on", read apart: the switch ticked in Settings, and
     * the service connected. A ticked switch with no connection blocks nothing, and the
     * explanation screen tells the user that case from the one where the switch is off.
     */
    private fun accessibilityDetails(): Map<String, Boolean> = mapOf(
        "enabledInSettings" to isAccessibilityServiceEnabled(),
        "connected" to BlockingAccessibilityService.isConnected,
    )

    private fun usageAccessStatus(): String {
        return if (AppUsageClock.hasAccess(this)) "approved" else "denied"
    }

    /**
     * The app's own page in the system Settings. The notification settings fall
     * back to it when the permission was refused for good; the accessibility
     * switch never comes here, it has its explanation screen.
     */
    private fun openAppSettings(): Boolean {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            android.net.Uri.fromParts("package", packageName, null),
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return true
    }

    private fun openAccessibilitySettings(): Boolean {
        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return true
    }

    private fun openUsageAccessSettings(): Boolean {
        val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return true
    }

    /**
     * Every app with a launcher icon, preinstalled or not: the apps a user may want to
     * block (YouTube, Chrome, the Play Store...). Listing them and encoding their icons
     * is slow, so it runs off the main thread and the answer goes back on it.
     */
    private fun listLaunchableApps(result: MethodChannel.Result) {
        appListReader.execute {
            val apps = try {
                launchableAppsPayload()
            } catch (error: Exception) {
                runOnUiThread { result.error("LIST_APPS_FAILED", error.message, null) }
                return@execute
            }
            runOnUiThread { result.success(apps) }
        }
    }

    /**
     * The apps the picker offers, each with its icon, sorted by name. Only the roles the
     * picker must never offer are left out, see [SystemPackages.pickerExcluded].
     */
    private fun launchableAppsPayload(): List<Map<String, Any?>> {
        val launchIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val activities = packageManager.queryIntentActivities(launchIntent, 0)
        val blockedPackages = BlockPolicyRepository.getBlockedPackages(this)
        val excluded = SystemPackages.pickerExcluded(this)
        val apps = linkedMapOf<String, Map<String, Any?>>()

        for (resolveInfo in activities) {
            val activityInfo = resolveInfo.activityInfo ?: continue
            val packageName = activityInfo.packageName?.trim().orEmpty()
            if (packageName.isEmpty() || packageName in excluded) continue
            if (apps.containsKey(packageName)) continue

            val label = resolveInfo.loadLabel(packageManager)?.toString()?.trim()
            apps[packageName] = mapOf(
                "name" to if (!label.isNullOrEmpty()) label else packageName,
                "packageName" to packageName,
                "icon" to AppIconCache.pngFor(this, resolveInfo),
                "isBlocked" to blockedPackages.contains(packageName),
            )
        }

        return apps.values.sortedBy {
            (it["name"] as? String)?.lowercase(Locale.getDefault()) ?: ""
        }
    }

    /**
     * Today's foreground time as the blocking engine counts it: per app package, per
     * category and per limited website. Read off the main thread, answered on it.
     */
    private fun readTodayUsage(result: MethodChannel.Result) {
        usageReader.execute {
            val payload = try {
                todayUsagePayload()
            } catch (_: Exception) {
                null
            }
            runOnUiThread { result.success(payload) }
        }
    }

    /**
     * Today's screen time and its daily average, as the hub shows them. Read off the main
     * thread like the usage. A figure that cannot be read is answered as null.
     */
    private fun readScreenTime(result: MethodChannel.Result) {
        usageReader.execute {
            val payload = try {
                screenTimePayload()
            } catch (_: Exception) {
                null
            }
            runOnUiThread { result.success(payload) }
        }
    }

    private fun screenTimePayload(): Map<String, Long?> {
        val figures = ScreenTimeReport.figures(this, System.currentTimeMillis())
        return mapOf(
            "todayMillis" to figures?.todayMillis,
            "averageDailyMillis" to figures?.averageDailyMillis,
        )
    }

    private fun todayUsagePayload(): Map<String, Any?> {
        // Null without usage access: the editor then shows no time rather than a silent zero.
        val packages = AppUsageClock.totalsMillis(this, System.currentTimeMillis(), null)
        val categories = packages?.let { totals ->
            SystemPackages.categoryKeys.associateWith { key ->
                SystemPackages.packagesInCategories(this, listOf(key)).sumOf { totals[it] ?: 0L }
            }
        }.orEmpty()
        return mapOf(
            "hasUsageAccess" to (packages != null),
            "packages" to packages.orEmpty(),
            "categories" to categories,
            "websites" to BlockPolicyRepository.websiteUsageToday(this),
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ceoos.app/app_env")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTestFlight" -> result.success(false)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ceoos.app/focus")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAuthorized" -> result.success(isProtectionActive())
                    "getAuthorizationStatus" -> result.success(protectionStatus())
                    "getAccessibilityStatus" -> result.success(protectionStatus())
                    "getAccessibilityDetails" -> result.success(accessibilityDetails())
                    "getUsageAccessStatus" -> result.success(usageAccessStatus())
                    "openSystemSettings" -> result.success(openAppSettings())
                    "openAccessibilitySettings" -> result.success(openAccessibilitySettings())
                    "openUsageAccessSettings" -> result.success(openUsageAccessSettings())
                    "listLaunchableApps" -> listLaunchableApps(result)
                    "getTodayUsage" -> readTodayUsage(result)
                    "getScreenTimeSummary" -> readScreenTime(result)
                    "syncClassicShieldConfig" -> {
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        val categories = call.argument<List<String>>("categories") ?: emptyList()
                        val websites = call.argument<List<String>>("websites") ?: emptyList()
                        BlockPolicyRepository.updateClassicShieldConfig(this, packages, websites, categories)
                        BlockPolicyRepository.setAdultShieldActive(
                            this,
                            call.argument<Boolean>("adultShield") ?: false,
                        )
                        BlockingAccessibilityService.requestImmediateEvaluation()
                        result.success(null)
                    }
                    "syncClassicPauseSchedule" -> {
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        val categories = call.argument<List<String>>("categories") ?: emptyList()
                        val websites = call.argument<List<String>>("websites") ?: emptyList()
                        BlockPolicyRepository.updateClassicPauseConfig(this, packages, websites, categories)
                        @Suppress("UNCHECKED_CAST")
                        val periods = call.argument<List<Map<String, Any?>>>("periods") ?: emptyList()
                        ClassicPauseScheduler.syncPauseSchedule(this, periods)
                        result.success(null)
                    }
                    "syncClassicDailyLimits" -> {
                        @Suppress("UNCHECKED_CAST")
                        val entries = call.argument<List<Map<String, Any?>>>("entries") ?: emptyList()
                        ClassicDailyLimitTracker.syncDailyLimits(this, entries)
                        result.success(null)
                    }
                    "syncScreenTimeLanguage" -> {
                        BlockingNotifications.saveLanguage(this, call.argument<String>("language"))
                        result.success(null)
                    }
                    "setClassicShieldEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        BlockPolicyRepository.setClassicShieldActive(this, enabled)
                        BlockingAccessibilityService.requestImmediateEvaluation()
                        result.success(null)
                    }
                    "startCeoShield" -> {
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        val endsAtMillis = call.argument<Number>("endsAtMillis")?.toLong() ?: 0L
                        when {
                            endsAtMillis <= System.currentTimeMillis() ->
                                result.error("invalid_end", "endsAtMillis must be in the future", null)
                            // Refused rather than started blind: with the service
                            // off, nothing would be blocked while the session counted down.
                            !isProtectionActive() ->
                                result.error(
                                    "service_disconnected",
                                    "The accessibility service is not connected",
                                    null,
                                )
                            else -> {
                                if (packages.isNotEmpty()) {
                                    BlockPolicyRepository.updateBlackoutAllowlist(this, packages)
                                }
                                BlockPolicyRepository.startCeoShield(this, endsAtMillis)
                                BlockingAccessibilityService.requestImmediateEvaluation()
                                result.success(null)
                            }
                        }
                    }
                    "stopShield" -> {
                        BlockPolicyRepository.stopShielding(this)
                        BlockingAccessibilityService.requestImmediateEvaluation()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
