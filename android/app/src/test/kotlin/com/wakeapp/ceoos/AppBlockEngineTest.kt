package com.wakeapp.ceoos

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AppBlockEngineTest {

    private val wakePackageName = "com.wakeapp.ceoos"

    private fun baseState(
        focusEnabled: Boolean = false,
        blackoutEnabled: Boolean = false,
        classicEnabled: Boolean = false,
        classicPauseEnabled: Boolean = false,
        focusBlockedPackages: Set<String> = emptySet(),
        classicBlockedPackages: Set<String> = emptySet(),
        classicPauseBlockedPackages: Set<String> = emptySet(),
        exceededPackages: Set<String> = emptySet(),
        blockedDomains: Set<String> = emptySet(),
        exceededDomains: Set<String> = emptySet(),
        blackoutAllowedPackages: Set<String> = emptySet(),
        homePackages: Set<String> = emptySet(),
    ) = BlockPolicyState(
        currentMode = ActiveMode.NONE,
        focusEnabled = focusEnabled,
        blackoutEnabled = blackoutEnabled,
        classicEnabled = classicEnabled,
        classicPauseEnabled = classicPauseEnabled,
        focusBlockedPackages = focusBlockedPackages,
        classicBlockedPackages = classicBlockedPackages,
        classicBlockedDomains = emptySet(),
        classicPauseBlockedPackages = classicPauseBlockedPackages,
        classicPauseBlockedDomains = emptySet(),
        exceededPackages = exceededPackages,
        exceededDomains = exceededDomains,
        blockedPackages = emptySet(),
        blockedDomains = blockedDomains,
        blackoutAllowedPackages = blackoutAllowedPackages,
        homePackages = homePackages,
        wakePackageName = wakePackageName,
    )

    private fun appSnapshot(packageName: String?) = ForegroundSnapshot(
        packageName = packageName,
    )

    private fun browserSnapshot(packageName: String, url: String?) = ForegroundSnapshot(
        packageName = packageName,
        detectedBrowserUrl = url,
        isBrowser = true,
    )

    private val engine = AppBlockEngine()

    @Test
    fun `empty package name is ignored as transient`() {
        val decision = engine.evaluate(appSnapshot(""), baseState(), isGateVisible = false)
        assertEquals(BlockDecision.IgnoreTransient, decision)
    }

    @Test
    fun `own package is ignored as transient while the gate is visible`() {
        val decision = engine.evaluate(
            appSnapshot(wakePackageName),
            baseState(blackoutEnabled = true),
            isGateVisible = true,
        )
        assertEquals(BlockDecision.IgnoreTransient, decision)
    }

    @Test
    fun `system exempt package is always allowed even under blackout`() {
        val state = baseState(blackoutEnabled = true)
        val decision = engine.evaluate(appSnapshot("com.android.systemui"), state, isGateVisible = false)
        assertEquals(BlockDecision.Allow, decision)
    }

    @Test
    fun `home launcher package is always allowed even under blackout`() {
        val state = baseState(blackoutEnabled = true, homePackages = setOf("com.oem.launcher"))
        val decision = engine.evaluate(appSnapshot("com.oem.launcher"), state, isGateVisible = false)
        assertEquals(BlockDecision.Allow, decision)
    }

    @Test
    fun `blocked browser domain wins over blackout mode`() {
        val state = baseState(
            blackoutEnabled = true,
            blockedDomains = setOf("example.com"),
        )
        val decision = engine.evaluate(
            browserSnapshot("com.android.chrome", "https://example.com/page"),
            state,
            isGateVisible = false,
        )
        assertTrue(decision is BlockDecision.BlockUrl)
        assertEquals("blocked_website", (decision as BlockDecision.BlockUrl).reason)
        assertEquals("example.com", decision.target)
    }

    @Test
    fun `blocked browser domain matches subdomains`() {
        val state = baseState(blockedDomains = setOf("example.com"))
        val decision = engine.evaluate(
            browserSnapshot("com.android.chrome", "https://mail.example.com/inbox"),
            state,
            isGateVisible = false,
        )
        assertTrue(decision is BlockDecision.BlockUrl)
        assertEquals("blocked_website", (decision as BlockDecision.BlockUrl).reason)
    }

    @Test
    fun `exceeded browser domain blocks with daily_limit reason when not explicitly blocked`() {
        val state = baseState(exceededDomains = setOf("news.com"))
        val decision = engine.evaluate(
            browserSnapshot("com.android.chrome", "https://news.com/latest"),
            state,
            isGateVisible = false,
        )
        assertTrue(decision is BlockDecision.BlockUrl)
        assertEquals("daily_limit", (decision as BlockDecision.BlockUrl).reason)
    }

    @Test
    fun `browser on an unlisted domain falls through to app-level rules`() {
        val state = baseState(blockedDomains = setOf("example.com"), blackoutEnabled = true)
        val decision = engine.evaluate(
            browserSnapshot("com.android.chrome", "https://unrelated.com/page"),
            state,
            isGateVisible = false,
        )
        assertTrue(decision is BlockDecision.BlockApp)
        assertEquals("blackout", (decision as BlockDecision.BlockApp).reason)
    }

    @Test
    fun `browser signal is ignored when isBrowser is false`() {
        // A non-browser snapshot carrying a detectedBrowserUrl (shouldn't normally happen) must not
        // trigger domain-based blocking - isBrowser is the gate, not the presence of a URL.
        val snapshot = ForegroundSnapshot(
            packageName = "com.some.app",
            detectedBrowserUrl = "https://example.com",
            isBrowser = false,
        )
        val state = baseState(blockedDomains = setOf("example.com"))
        val decision = engine.evaluate(snapshot, state, isGateVisible = false)
        assertEquals(BlockDecision.Allow, decision)
    }

    @Test
    fun `blackout blocks a package not in the allowlist`() {
        val state = baseState(blackoutEnabled = true, blackoutAllowedPackages = setOf("com.dialer"))
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "blackout"), decision)
    }

    @Test
    fun `blackout allows a package present in the allowlist`() {
        val state = baseState(blackoutEnabled = true, blackoutAllowedPackages = setOf("com.dialer"))
        val decision = engine.evaluate(appSnapshot("com.dialer"), state, isGateVisible = false)
        assertEquals(BlockDecision.Allow, decision)
    }

    @Test
    fun `blackout takes priority over focus`() {
        val state = baseState(
            blackoutEnabled = true,
            focusEnabled = true,
            focusBlockedPackages = setOf("com.social.app"),
        )
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "blackout"), decision)
    }

    @Test
    fun `focus blocks a package on its list`() {
        val state = baseState(focusEnabled = true, focusBlockedPackages = setOf("com.social.app"))
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "focus"), decision)
    }

    @Test
    fun `focus takes priority over an exceeded daily limit package`() {
        val state = baseState(
            focusEnabled = true,
            focusBlockedPackages = setOf("com.social.app"),
            exceededPackages = setOf("com.social.app"),
        )
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "focus"), decision)
    }

    @Test
    fun `exceeded daily limit package is blocked on its own`() {
        val state = baseState(exceededPackages = setOf("com.social.app"))
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "daily_limit"), decision)
    }

    @Test
    fun `exceeded daily limit takes priority over classic pause`() {
        val state = baseState(
            exceededPackages = setOf("com.social.app"),
            classicPauseEnabled = true,
            classicPauseBlockedPackages = setOf("com.social.app"),
        )
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "daily_limit"), decision)
    }

    @Test
    fun `classic pause takes priority over classic`() {
        val state = baseState(
            classicPauseEnabled = true,
            classicPauseBlockedPackages = setOf("com.social.app"),
            classicEnabled = true,
            classicBlockedPackages = setOf("com.social.app"),
        )
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "scheduled_pause"), decision)
    }

    @Test
    fun `classic mode blocks a package on its own list`() {
        val state = baseState(classicEnabled = true, classicBlockedPackages = setOf("com.social.app"))
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.BlockApp("com.social.app", "blocked_app"), decision)
    }

    @Test
    fun `classic mode does not block a package that is disabled`() {
        val state = baseState(classicEnabled = false, classicBlockedPackages = setOf("com.social.app"))
        val decision = engine.evaluate(appSnapshot("com.social.app"), state, isGateVisible = false)
        assertEquals(BlockDecision.Allow, decision)
    }

    @Test
    fun `no active rule allows the app`() {
        val decision = engine.evaluate(appSnapshot("com.social.app"), baseState(), isGateVisible = false)
        assertEquals(BlockDecision.Allow, decision)
    }
}
