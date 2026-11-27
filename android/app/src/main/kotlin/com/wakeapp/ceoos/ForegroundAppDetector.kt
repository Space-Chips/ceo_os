package com.wakeapp.ceoos

import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import java.util.Locale

/** One app window as the blocking engine sees it. [detectedBrowserUrl] is set only for browsers. */
data class ForegroundSnapshot(
    val packageName: String?,
    val isBrowser: Boolean = false,
    val detectedBrowserUrl: String? = null,
)

class ForegroundAppDetector {
    companion object {
        private data class BrowserProfile(
            val packageName: String,
            val exactViewIds: Set<String>,
            val viewIdHints: Set<String>,
            val allowTopToolbarTextFallback: Boolean = false,
        )

        // Chromium-derived browsers overwhelmingly reuse these view-id suffixes
        // for their address bar, regardless of package name or OEM skin.
        private val commonAddressBarHints = setOf(
            ":id/url_bar",
            ":id/location_bar",
            ":id/search_box",
            ":id/search_src_text",
            ":id/address_bar",
            ":id/toolbar_url",
            ":id/omnibox",
            ":id/address",
            ":id/url",
            ":id/mini_url",
        )

        // Any browser not explicitly profiled below still gets evaluated
        // through this generic profile instead of being skipped outright:
        // isAddressBarNode() matches on the hints above, and
        // allowTopToolbarTextFallback lets the tree walk scan the toolbar area for
        // anything domain-shaped if no address bar answers. A wrong/missing
        // per-browser profile used to mean "never evaluated for URL blocking",
        // which is why website blocking could silently do nothing on browsers
        // outside a 4-package allowlist.
        private fun genericProfile(packageName: String) = BrowserProfile(
            packageName = packageName,
            exactViewIds = emptySet(),
            viewIdHints = commonAddressBarHints,
            allowTopToolbarTextFallback = true,
        )

        // Chrome and its Beta, Dev and Canary builds share the same view ids.
        private fun chromeFamilyProfile(packageName: String) = BrowserProfile(
            packageName = packageName,
            exactViewIds = setOf("url_bar", "search_box", "search_src_text", "location_bar")
                .mapTo(linkedSetOf()) { "$packageName:id/$it" },
            viewIdHints = commonAddressBarHints,
            allowTopToolbarTextFallback = true,
        )

        private val browserProfiles = listOf(
            chromeFamilyProfile("com.android.chrome"),
            chromeFamilyProfile("com.chrome.beta"),
            chromeFamilyProfile("com.chrome.dev"),
            chromeFamilyProfile("com.chrome.canary"),
            BrowserProfile(
                packageName = "com.brave.browser",
                exactViewIds = setOf(
                    "com.brave.browser:id/url_bar",
                    "com.brave.browser:id/search_box",
                    "com.brave.browser:id/search_src_text",
                    "com.brave.browser:id/location_bar",
                ),
                viewIdHints = commonAddressBarHints,
                allowTopToolbarTextFallback = true,
            ),
            BrowserProfile(
                packageName = "com.huawei.browser",
                exactViewIds = setOf(
                    "com.huawei.browser:id/url_bar",
                    "com.huawei.browser:id/address_bar",
                    "com.huawei.browser:id/url",
                    "com.huawei.browser:id/address",
                    "com.huawei.browser:id/search_src_text",
                ),
                viewIdHints = commonAddressBarHints,
                allowTopToolbarTextFallback = true,
            ),
            BrowserProfile(
                packageName = "com.google.android.googlequicksearchbox",
                exactViewIds = setOf(
                    "com.google.android.googlequicksearchbox:id/url_bar",
                    "com.google.android.googlequicksearchbox:id/location_bar",
                    "com.google.android.googlequicksearchbox:id/googleapp_url_bar",
                    "com.google.android.googlequicksearchbox:id/web_address_bar",
                    "com.google.android.googlequicksearchbox:id/search_src_text",
                    "com.google.android.googlequicksearchbox:id/search_box",
                    "com.google.android.googlequicksearchbox:id/omnibox_text",
                ),
                viewIdHints = commonAddressBarHints,
                allowTopToolbarTextFallback = true,
            ),
            // Generic profiles: no exact-id knowledge, rely on the shared hint
            // set + top-toolbar text fallback to still catch these browsers.
            genericProfile("com.sec.android.app.sbrowser"), // Samsung Internet
            genericProfile("org.mozilla.firefox"),
            genericProfile("org.mozilla.focus"),
            genericProfile("com.opera.browser"),
            genericProfile("com.opera.mini.native"),
            genericProfile("com.microsoft.emmx"), // Edge
            genericProfile("com.duckduckgo.mobile.android"),
            genericProfile("com.UCMobile.intl"),
            genericProfile("com.android.browser"), // AOSP/OEM stock browser
            genericProfile("com.mi.globalbrowser"), // Mi Browser
            genericProfile("com.vivo.browser"),
            genericProfile("com.heytap.browser"), // Oppo/Realme Browser
            genericProfile("mark.via.gp"), // Via Browser
            genericProfile("com.kiwibrowser.browser"),
            genericProfile("com.hihonor.browser"), // Honor (post Huawei split)
            genericProfile("com.vivaldi.browser"),
            genericProfile("org.mozilla.firefox_beta"),
            genericProfile("org.mozilla.fenix"), // Firefox Nightly
            genericProfile("org.torproject.torbrowser"),
            genericProfile("com.opera.gx"),
            genericProfile("com.yandex.browser"),
            genericProfile("com.ecosia.android"),
        )

        private val packagesToProfile = buildMap<String, BrowserProfile> {
            browserProfiles.forEach { profile ->
                put(profile.packageName, profile)
            }
        }

        fun isBrowserPackage(packageName: String?): Boolean {
            if (packageName.isNullOrBlank()) return false
            return packagesToProfile.containsKey(packageName)
        }

        private const val retainedDomainWindowMillis = 1_200L
        private const val maxTreeNodes = 420
        private const val maxTreeDepth = 10

        // The top (or bottom) band of a window where an address bar sits, as a share of
        // the window's height. Measured against the window, so it holds in a split
        // screen or a floating window as well as full screen.
        private const val addressBarBandShare = 0.25f
    }

    private data class RecentDetectedDomain(
        val domain: String,
        val atElapsedMillis: Long,
    )

    private val recentDetectedDomainsByPackage = mutableMapOf<String, RecentDetectedDomain>()

    /**
     * The snapshot of one app window, from its root node. A browser is the only
     * case that reads the tree, and it does so once. [frame] is the window's bounds
     * on the screen: every position test is made against it, not against the screen.
     * [eventSource] is the node that raised the event, when there is one: an address
     * bar that changed is read before any walk.
     */
    fun snapshotOf(
        root: AccessibilityNodeInfo,
        frame: Rect,
        eventSource: AccessibilityNodeInfo? = null,
    ): ForegroundSnapshot {
        val packageName = root.packageName?.toString()?.trim()?.ifEmpty { null }
        if (!isBrowserPackage(packageName)) {
            return ForegroundSnapshot(packageName = packageName)
        }

        // AccessibilityNodeInfo tree walks are inherently flaky - a node can go
        // stale mid-read on some OEMs/Android versions and throw. Never let that
        // take down the event callback: fall back to "no browser signal detected"
        // rather than crashing the service.
        return try {
            val detectedNow = detectBrowserUrl(root, frame, eventSource, packageName)
            ForegroundSnapshot(
                packageName = packageName,
                isBrowser = true,
                detectedBrowserUrl = resolveDetectedDomain(packageName, detectedNow),
            )
        } catch (_: Exception) {
            ForegroundSnapshot(packageName = packageName, isBrowser = true)
        }
    }

    private fun detectBrowserUrl(
        root: AccessibilityNodeInfo,
        frame: Rect,
        eventSource: AccessibilityNodeInfo?,
        packageName: String?,
    ): String? {
        val profile = packageName?.let { packagesToProfile[it] } ?: return null
        eventSource?.let { source ->
            extractFromAddressNode(source, profile, frame)?.let { return it }
        }
        findByExactViewId(root, profile, frame)?.let { return it }
        return findDomainInTree(root, profile, frame)
    }

    private fun resolveDetectedDomain(packageName: String?, detectedNow: String?): String? {
        val browserPackage = packageName?.trim().orEmpty()
        if (browserPackage.isEmpty()) return detectedNow

        val now = SystemClock.elapsedRealtime()
        if (detectedNow != null) {
            recentDetectedDomainsByPackage[browserPackage] = RecentDetectedDomain(
                domain = detectedNow,
                atElapsedMillis = now,
            )
            return detectedNow
        }

        val recent = recentDetectedDomainsByPackage[browserPackage] ?: return null
        if (now - recent.atElapsedMillis <= retainedDomainWindowMillis) {
            return recent.domain
        }
        recentDetectedDomainsByPackage.remove(browserPackage)
        return null
    }

    /**
     * The address bar by its known view id. The system looks the id up directly, which
     * is far cheaper than walking the whole tree for it.
     */
    private fun findByExactViewId(
        root: AccessibilityNodeInfo,
        profile: BrowserProfile,
        frame: Rect,
    ): String? {
        for (viewId in profile.exactViewIds) {
            val nodes = root.findAccessibilityNodeInfosByViewId(viewId) ?: continue
            for (node in nodes) {
                extractFromAddressNode(node, profile, frame)?.let { return it }
            }
        }
        return null
    }

    /**
     * The one walk of a browser window. It keeps the best address-bar node and, on
     * browsers that allow it, the best text in the top toolbar. The address bar wins
     * when both exist.
     */
    private fun findDomainInTree(
        root: AccessibilityNodeInfo,
        profile: BrowserProfile,
        frame: Rect,
    ): String? {
        val visited = mutableSetOf<Int>()
        var addressDomain: String? = null
        var addressScore = Int.MIN_VALUE
        var toolbarDomain: String? = null
        var toolbarScore = Int.MIN_VALUE

        fun visit(node: AccessibilityNodeInfo?, depth: Int) {
            if (node == null || depth > maxTreeDepth) return
            val identity = System.identityHashCode(node)
            if (!visited.add(identity) || visited.size > maxTreeNodes) return

            extractFromAddressNode(node, profile, frame)?.let { domain ->
                val score = scoreAddressNode(node, profile, frame)
                if (score > addressScore) {
                    addressScore = score
                    addressDomain = domain
                }
            }

            if (profile.allowTopToolbarTextFallback) {
                val bounds = Rect()
                node.getBoundsInScreen(bounds)
                val className = node.className?.toString()?.lowercase(Locale.US).orEmpty()
                val canContainAddressText =
                    className.contains("edittext") || className.contains("textview")
                if (canContainAddressText && isTopToolbarBounds(bounds, frame)) {
                    candidateTexts(node).forEach { raw ->
                        BrowserBlockCoordinator.normalizeDomainToken(raw)?.let { domain ->
                            val score = bounds.width().coerceAtLeast(0) + frameTopBias(bounds, frame)
                            if (score > toolbarScore) {
                                toolbarScore = score
                                toolbarDomain = domain
                            }
                        }
                    }
                }
            }

            for (index in 0 until node.childCount) {
                visit(node.getChild(index), depth + 1)
            }
        }

        visit(root, 0)
        return addressDomain ?: toolbarDomain
    }

    private fun isAddressBarNode(
        node: AccessibilityNodeInfo,
        profile: BrowserProfile,
    ): Boolean {
        val viewId = node.viewIdResourceName?.lowercase(Locale.US).orEmpty()
        if (viewId.isEmpty()) return false
        if (profile.exactViewIds.contains(viewId)) return true
        return profile.viewIdHints.any { viewId.contains(it) }
    }

    /**
     * An address bar is wide and short, and sits in the top band of its window, or in
     * the bottom band on browsers that moved it there.
     */
    private fun isAddressBarBounds(bounds: Rect, frame: Rect): Boolean {
        if (bounds.isEmpty) return false
        if (bounds.top < frame.top) return false
        if (bounds.width() < bounds.height() * 2) return false
        val band = addressBarBand(frame)
        return bounds.top - frame.top <= band || frame.bottom - bounds.bottom <= band
    }

    /**
     * The text fallback reads the top band of the window only: a link near the bottom
     * is page content, not the address, so it must never set the domain.
     */
    private fun isTopToolbarBounds(bounds: Rect, frame: Rect): Boolean =
        isAddressBarBounds(bounds, frame) && bounds.top - frame.top <= addressBarBand(frame)

    private fun addressBarBand(frame: Rect): Int = (frame.height() * addressBarBandShare).toInt()

    /** Higher for a node nearer the top of its window: the tie-breaker between toolbar candidates. */
    private fun frameTopBias(bounds: Rect, frame: Rect): Int =
        (frame.height() - (bounds.top - frame.top)).coerceAtLeast(0)

    private fun candidateTexts(node: AccessibilityNodeInfo): Sequence<String> = sequence {
        node.text?.toString()?.let { yield(it) }
        node.contentDescription?.toString()?.let { yield(it) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            node.hintText?.toString()?.let { yield(it) }
        }
    }

    private fun scoreAddressNode(
        node: AccessibilityNodeInfo,
        profile: BrowserProfile,
        frame: Rect,
    ): Int {
        val bounds = Rect()
        node.getBoundsInScreen(bounds)
        val viewId = node.viewIdResourceName?.lowercase(Locale.US).orEmpty()
        val hintScore = when {
            profile.exactViewIds.contains(viewId) -> 2_000
            else -> {
                val hint = profile.viewIdHints.maxOfOrNull { candidate ->
                    if (viewId.contains(candidate)) candidate.length else 0
                } ?: 0
                hint * 100
            }
        }
        val widthScore = bounds.width().coerceAtLeast(0)
        return hintScore + widthScore + frameTopBias(bounds, frame)
    }

    private fun extractFromAddressNode(
        node: AccessibilityNodeInfo,
        profile: BrowserProfile,
        frame: Rect,
    ): String? {
        if (!isAddressBarNode(node, profile)) return null
        val bounds = Rect()
        node.getBoundsInScreen(bounds)
        if (!isAddressBarBounds(bounds, frame)) return null
        candidateTexts(node).forEach { raw ->
            BrowserBlockCoordinator.normalizeDomainToken(raw)?.let { return it }
        }
        return null
    }
}
