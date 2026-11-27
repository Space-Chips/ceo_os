package com.wakeapp.ceoos

import android.app.usage.UsageStatsManager
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowUsageStatsManager

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [29]) // matches the Huawei/Android 10 device this feature is validated against
class BlockPolicyRepositoryTest {

    private lateinit var context: Context

    private fun prefs() = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
    }

    private fun snapshot(packageName: String?, url: String? = null, isBrowser: Boolean = false) = ForegroundSnapshot(
        packageName = packageName,
        detectedBrowserUrl = url,
        isBrowser = isBrowser,
    )

    // --- readState: defaults & shield flags ---

    @Test
    fun `readState defaults everything to disabled and empty when no prefs are set`() {
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertFalse(state.focusEnabled)
        assertFalse(state.blackoutEnabled)
        assertFalse(state.classicEnabled)
        assertFalse(state.classicPauseEnabled)
        assertTrue(state.focusBlockedPackages.isEmpty())
        assertTrue(state.blockedPackages.isEmpty())
        assertTrue(state.blockedDomains.isEmpty())
        assertEquals(ActiveMode.NONE, state.currentMode)
    }

    @Test
    fun `readState reflects the shield flags and resolves current mode by priority`() {
        prefs().edit()
            .putBoolean("ceo_shield_active", true)
            .putBoolean("focus_shield_active", true)
            .apply()
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.blackoutEnabled)
        assertTrue(state.focusEnabled)
        // Blackout outranks focus in ModeResolver's priority order.
        assertEquals(ActiveMode.BLACKOUT, state.currentMode)
    }

    @Test
    fun `wakePackageName is always the app's own package`() {
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertEquals(context.packageName, state.wakePackageName)
    }

    @Test
    fun `blackoutAllowedPackages always contains the app's own package`() {
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.blackoutAllowedPackages.contains(context.packageName))
    }

    // --- updateFocusSelection / readState round-trip ---

    @Test
    fun `updateFocusSelection is readable back through readState`() {
        BlockPolicyRepository.updateFocusSelection(context, listOf("com.social.app", "com.game.app"))
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertEquals(setOf("com.social.app", "com.game.app"), state.focusBlockedPackages)
    }

    // --- classic shield: packages + domains, gated by the enabled flag ---

    @Test
    fun `classic block list feeds blockedPackages and blockedDomains only when classic is enabled`() {
        BlockPolicyRepository.updateClassicShieldConfig(
            context,
            packages = listOf("com.social.app"),
            websites = listOf("https://www.example.com"),
        )
        val disabledState = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(disabledState.blockedPackages.isEmpty())
        assertTrue(disabledState.blockedDomains.isEmpty())

        BlockPolicyRepository.setClassicShieldActive(context, true)
        val enabledState = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertEquals(setOf("com.social.app"), enabledState.blockedPackages)
        assertEquals(setOf("example.com"), enabledState.blockedDomains)
    }

    @Test
    fun `classic pause block list feeds blockedPackages and blockedDomains only when active`() {
        BlockPolicyRepository.updateClassicPauseConfig(
            context,
            packages = listOf("com.game.app"),
            websites = listOf("news.com"),
        )
        val disabledState = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(disabledState.blockedPackages.isEmpty())

        BlockPolicyRepository.setClassicPauseShieldActive(context, true)
        val enabledState = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertEquals(setOf("com.game.app"), enabledState.blockedPackages)
        assertEquals(setOf("news.com"), enabledState.blockedDomains)
    }

    @Test
    fun `exceeded packages and domains are always included regardless of classic mode`() {
        prefs().edit()
            .putString("classic_daily_limit_exceeded_packages", JSONArray(listOf("com.exceeded.app")).toString())
            .putString("classic_daily_limit_exceeded_websites", JSONArray(listOf("exceeded.com")).toString())
            .apply()
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.blockedPackages.contains("com.exceeded.app"))
        assertTrue(state.blockedDomains.contains("exceeded.com"))
        assertEquals(ActiveMode.DAILY_LIMIT, state.currentMode)
    }

    // --- updateBlackoutAllowlist ---

    @Test
    fun `updateBlackoutAllowlist entries appear in blackoutAllowedPackages`() {
        BlockPolicyRepository.updateBlackoutAllowlist(context, listOf("com.essential.app", "  ", "com.other"))
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.blackoutAllowedPackages.contains("com.essential.app"))
        assertTrue(state.blackoutAllowedPackages.contains("com.other"))
    }

    @Test
    fun `homePackages passed in are always allowed during blackout`() {
        val state = BlockPolicyRepository.readState(context, homePackages = setOf("com.oem.launcher"))
        assertTrue(state.blackoutAllowedPackages.contains("com.oem.launcher"))
        assertEquals(setOf("com.oem.launcher"), state.homePackages)
    }

    // --- malformed input must never crash: silently degrade to empty ---

    @Test
    fun `malformed JSON in the classic block list does not crash and yields empty sets`() {
        prefs().edit().putString("classic_block_list", "{not valid json").apply()
        BlockPolicyRepository.setClassicShieldActive(context, true)
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.classicBlockedPackages.isEmpty())
        assertTrue(state.classicBlockedDomains.isEmpty())
    }

    @Test
    fun `malformed JSON in exceeded packages does not crash and yields an empty set`() {
        prefs().edit().putString("classic_daily_limit_exceeded_packages", "not an array").apply()
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.exceededPackages.isEmpty())
    }

    @Test
    fun `blocked website entries are normalized through BrowserBlockCoordinator`() {
        BlockPolicyRepository.updateClassicShieldConfig(
            context,
            packages = emptyList(),
            websites = listOf("HTTPS://WWW.Example.COM/some/path"),
        )
        BlockPolicyRepository.setClassicShieldActive(context, true)
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertEquals(setOf("example.com"), state.blockedDomains)
    }

    // --- refreshDailyLimitState: no configured limits clears any stale exceeded state ---

    @Test
    fun `refreshDailyLimitState clears exceeded state when no limits are configured`() {
        prefs().edit()
            .putString("classic_daily_limit_exceeded_packages", JSONArray(listOf("com.stale.app")).toString())
            .putString("classic_daily_limit_exceeded_websites", JSONArray(listOf("stale.com")).toString())
            .apply()

        BlockPolicyRepository.refreshDailyLimitState(context, snapshot("com.some.app"))

        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.exceededPackages.isEmpty())
        assertTrue(state.exceededDomains.isEmpty())
    }

    @Test
    fun `refreshDailyLimitState marks a package as exceeded once its usage passes the configured limit`() {
        val config = JSONObject().put("package_limits", JSONObject().put("com.social.app", 30))
        prefs().edit().putString("classic_daily_limit_config", config.toString()).apply()

        val now = System.currentTimeMillis()
        val usageStatsManager = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        shadowOf(usageStatsManager).addUsageStats(
            UsageStatsManager.INTERVAL_DAILY,
            ShadowUsageStatsManager.UsageStatsBuilder.newBuilder()
                .setPackageName("com.social.app")
                .setFirstTimeStamp(now - 3_600_000L)
                .setLastTimeStamp(now)
                .setTotalTimeInForeground(45 * 60_000L) // 45 min of usage, above the 30-min limit
                .build(),
        )

        BlockPolicyRepository.refreshDailyLimitState(context, snapshot("com.social.app"))

        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertTrue(state.exceededPackages.contains("com.social.app"))
        assertEquals(ActiveMode.DAILY_LIMIT, state.currentMode)
    }

    @Test
    fun `refreshDailyLimitState does not flag a package below its configured limit`() {
        val config = JSONObject().put("package_limits", JSONObject().put("com.social.app", 120))
        prefs().edit().putString("classic_daily_limit_config", config.toString()).apply()

        BlockPolicyRepository.refreshDailyLimitState(context, snapshot("com.social.app"))

        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertFalse(state.exceededPackages.contains("com.social.app"))
    }

    @Test
    fun `refreshDailyLimitState normalizes website limit keys`() {
        val config = JSONObject().put(
            "website_limits",
            JSONObject().put("WWW.Example.COM", 30),
        )
        prefs().edit().putString("classic_daily_limit_config", config.toString()).apply()

        // Should not throw, and should not mark anything exceeded on the very first tick
        // (no elapsed time has been accumulated yet for a domain we've never seen before).
        BlockPolicyRepository.refreshDailyLimitState(context, snapshot("com.android.chrome", "https://www.example.com", isBrowser = true))

        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertFalse(state.exceededDomains.contains("example.com"))
    }

    // --- helper getters delegate to readState correctly ---

    @Test
    fun `getBlockedPackages and getBlockedDomains reflect an active classic shield`() {
        BlockPolicyRepository.updateClassicShieldConfig(
            context,
            packages = listOf("com.social.app"),
            websites = listOf("example.com"),
        )
        BlockPolicyRepository.setClassicShieldActive(context, true)
        assertEquals(setOf("com.social.app"), BlockPolicyRepository.getBlockedPackages(context))
        assertEquals(setOf("example.com"), BlockPolicyRepository.getBlockedDomains(context))
    }

    @Test
    fun `stopShielding disables both focus and blackout flags`() {
        BlockPolicyRepository.setFocusShieldActive(context, true)
        BlockPolicyRepository.setCeoShieldActive(context, true)
        BlockPolicyRepository.stopShielding(context)
        val state = BlockPolicyRepository.readState(context, homePackages = emptySet())
        assertFalse(state.focusEnabled)
        assertFalse(state.blackoutEnabled)
    }
}
