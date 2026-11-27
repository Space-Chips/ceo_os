package com.wakeapp.ceoos

import android.accessibilityservice.AccessibilityService
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import java.time.LocalDate
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * App blocking entrypoint on Android.
 *
 * Every visible app window is checked on each evaluation. The window in front gets
 * the full-screen cover when it is blocked. A blocked window that is not in front (a
 * split screen, a picture-in-picture window) gets a cover over its own bounds only,
 * so the window in front stays usable. The node walks run on the main thread, where
 * Android delivers accessibility events. Everything heavier (reading the policy,
 * counting usage, updating the limits) runs on a background dispatcher.
 */
open class BlockingAccessibilityService : AccessibilityService() {
    private lateinit var foregroundAppDetector: ForegroundAppDetector
    private lateinit var appBlockEngine: AppBlockEngine
    private lateinit var appBlockingOverlay: AppBlockingOverlay
    private lateinit var windowCovers: WindowBlockCovers

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    // The policy is cached. It is read again only when a watched preference changes
    // (policyVersion), when the day changes, or when a Blackout reaches its end.
    private val policyVersion = AtomicInteger(0)
    private val policyReloading = AtomicBoolean(false)
    private val limitRefreshRunning = AtomicBoolean(false)

    @Volatile
    private var cachedPolicyState: BlockPolicyState? = null

    @Volatile
    private var cachedPolicyVersion: Int = -1

    @Volatile
    private var cachedPolicyDay: Long = -1L

    @Volatile
    private var cachedPolicyValidUntil: Long = 0L

    private var prefsListener: SharedPreferences.OnSharedPreferenceChangeListener? = null

    private var packageChangeReceiver: SystemPackageChangeReceiver? = null

    @Volatile
    private var gateShownForPackage: String? = null

    private var watchdogJob: Job? = null

    // Event evaluations run on the main thread, so the throttle state needs no lock.
    private val mainHandler = Handler(Looper.getMainLooper())
    private var lastEvaluationUptime = 0L
    private var trailingEvaluation: Runnable? = null

    private val observedPolicyKeys = setOf(
        "ceo_shield_active",
        "ceo_shield_ends_at",
        "classic_shield_active",
        "classic_pause_shield_active",
        "classic_daily_limit_exceeded_packages",
        "classic_daily_limit_exceeded_websites",
        "classic_block_list",
        "classic_pause_block_list",
        "blackout_allowed_packages",
        "adult_shield_active",
    )

    // The service config already keeps only these; the check stays so an event
    // outside them can never trigger a walk.
    private val watchedEventTypes = setOf(
        AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED,
        AccessibilityEvent.TYPE_WINDOWS_CHANGED,
        AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED,
    )

    companion object {
        // Events closer together than this are grouped into one evaluation.
        private const val evaluationIntervalMillis = 150L

        @Volatile
        private var instance: BlockingAccessibilityService? = null

        /**
         * True while Android keeps this service connected. MainActivity reads it:
         * a switch ticked in Settings blocks nothing until the service connects.
         */
        @Volatile
        var isConnected: Boolean = false

        /** A policy source changed: read it again and evaluate the screen. */
        fun requestImmediateEvaluation() {
            instance?.onPolicyChanged()
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        isConnected = true
        foregroundAppDetector = ForegroundAppDetector()
        appBlockEngine = AppBlockEngine()
        appBlockingOverlay = AppBlockingOverlay(this, serviceScope)
        windowCovers = WindowBlockCovers(this)
        registerPolicyListener()
        registerPackageChangeReceiver()
        requestPolicyReload()
        startWatchdog()
    }

    // Self-healing safety net: re-evaluate the real foreground state
    // periodically regardless of whether any accessibility event fired.
    // Event-driven detection can miss a transition on some OEMs (or a bug),
    // which previously left the block overlay stuck showing over the home
    // screen indefinitely - this guarantees it never drifts for more than a
    // few seconds from what should actually be on screen.
    private fun startWatchdog() {
        watchdogJob?.cancel()
        // Dispatchers.Main: the walks use AccessibilityNodeInfo, same as the
        // event callback (which the system always delivers on the main thread).
        // Walking from a background dispatcher is inconsistent with how the OS
        // exercises this API and is a plausible source of OEM-specific silent
        // failures.
        watchdogJob = serviceScope.launch(Dispatchers.Main) {
            while (isActive) {
                delay(4_000L)
                try {
                    evaluate(null)
                } catch (_: Exception) {
                }
            }
        }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        if (event.eventType !in watchedEventTypes) return

        // The system delivers this callback on the main thread with no crash
        // guard of its own - an uncaught exception here can silently disable
        // the whole accessibility service. Never let anything below escape.
        try {
            scheduleEvaluation(event.source)
        } catch (_: Exception) {
        }
    }

    /**
     * The first event is evaluated at once. The events that follow within
     * [evaluationIntervalMillis] of it are grouped into one evaluation at the end of that
     * interval. That evaluation always runs, so the screen is never left unchecked after
     * a burst, such as scrolling a page or a browser redrawing its toolbar.
     */
    private fun scheduleEvaluation(source: AccessibilityNodeInfo?) {
        val wait = lastEvaluationUptime + evaluationIntervalMillis - SystemClock.uptimeMillis()
        if (wait <= 0L) {
            evaluateNow(source)
        } else if (trailingEvaluation == null) {
            val task = Runnable {
                trailingEvaluation = null
                evaluateNow(null)
            }
            trailingEvaluation = task
            mainHandler.postDelayed(task, wait)
        }
    }

    /**
     * Evaluates the screen now. A grouped event carries no source: its node may be stale
     * by the time it runs, and the walk from the root reads the same address without it.
     */
    private fun evaluateNow(source: AccessibilityNodeInfo?) {
        lastEvaluationUptime = SystemClock.uptimeMillis()
        try {
            evaluate(source)
        } catch (_: Exception) {
            // A grouped evaluation runs from the handler, outside any event callback: an
            // exception here would crash the main thread.
        }
    }

    override fun onInterrupt() = Unit

    override fun onUnbind(intent: Intent?): Boolean {
        markDisconnected()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        super.onDestroy()
        markDisconnected()
        instance = null
        prefsListener?.let {
            getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
                .unregisterOnSharedPreferenceChangeListener(it)
        }
        prefsListener = null
        packageChangeReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
                // Already gone with the service.
            }
        }
        packageChangeReceiver = null
        watchdogJob?.cancel()
        watchdogJob = null
        trailingEvaluation?.let { mainHandler.removeCallbacks(it) }
        trailingEvaluation = null
        serviceScope.cancel()
        if (::appBlockingOverlay.isInitialized) {
            appBlockingOverlay.detach()
        }
        if (::windowCovers.isInitialized) {
            windowCovers.detach()
        }
        gateShownForPackage = null
    }

    /**
     * Keeps the Blackout allowlist in step with the apps installed and the next
     * alarm. The roles are also dropped here: anything that changed while the
     * service was down is picked up on connection.
     */
    private fun registerPackageChangeReceiver() {
        SystemPackages.invalidate()
        val receiver = SystemPackageChangeReceiver()
        val packageFilter = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REMOVED)
            addAction(Intent.ACTION_PACKAGE_REPLACED)
            addDataScheme("package")
        }
        val alarmFilter = IntentFilter(AlarmManager.ACTION_NEXT_ALARM_CLOCK_CHANGED)
        // System broadcasts still reach a receiver that is not exported.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, packageFilter, Context.RECEIVER_NOT_EXPORTED)
            registerReceiver(receiver, alarmFilter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, packageFilter)
            registerReceiver(receiver, alarmFilter)
        }
        packageChangeReceiver = receiver
    }

    /**
     * The service has stopped (disabled in Settings, or destroyed). Blocking
     * stops with it, so a running Blackout session is told that it no longer
     * blocks anything. Android can call both onUnbind and onDestroy: the first
     * call does the work, the second finds the flag already cleared.
     */
    private fun markDisconnected() {
        if (!isConnected) return
        isConnected = false
        try {
            if (cachedPolicyState?.blackoutEnabled == true) {
                BlockingNotifications.showProtectionCut(this)
            }
        } catch (_: Exception) {
            // A missing notification must not turn into a crash in the middle of
            // the service teardown.
        }
    }

    private fun onPolicyChanged() {
        policyVersion.incrementAndGet()
        requestPolicyReload()
    }

    /** The cached policy, or null before the first read. Asks for a read when the cache is out of date. */
    private fun currentPolicy(): BlockPolicyState? {
        val state = cachedPolicyState
        val stale = state == null ||
            cachedPolicyVersion != policyVersion.get() ||
            cachedPolicyDay != LocalDate.now().toEpochDay() ||
            System.currentTimeMillis() >= cachedPolicyValidUntil
        if (stale) requestPolicyReload()
        return state
    }

    /**
     * Reads the policy on a background thread, then evaluates the screen again on the
     * main thread. A change that lands during a read is picked up by a second read,
     * so the cache never keeps a value older than the last change it was asked about.
     */
    private fun requestPolicyReload() {
        if (!policyReloading.compareAndSet(false, true)) return
        serviceScope.launch {
            try {
                do {
                    val version = policyVersion.get()
                    val state = withContext(Dispatchers.Default) {
                        AdultDomainList.load(this@BlockingAccessibilityService)
                        BlockPolicyRepository.readState(this@BlockingAccessibilityService)
                    }
                    cachedPolicyState = state
                    cachedPolicyVersion = version
                    cachedPolicyDay = LocalDate.now().toEpochDay()
                    cachedPolicyValidUntil = if (state.blackoutEnabled && state.blackoutEndsAtMillis > 0L) {
                        state.blackoutEndsAtMillis
                    } else {
                        Long.MAX_VALUE
                    }
                } while (version != policyVersion.get())
            } finally {
                policyReloading.set(false)
            }
            withContext(Dispatchers.Main) {
                try {
                    evaluate(null)
                } catch (_: Exception) {
                }
            }
        }
    }

    /**
     * Daily-limit bookkeeping runs on a background thread. One run at a time: an
     * evaluation that finds one already running skips it, and the next evaluation
     * carries the same information.
     */
    private fun refreshDailyLimitsInBackground(snapshot: ForegroundSnapshot) {
        if (!limitRefreshRunning.compareAndSet(false, true)) return
        serviceScope.launch(Dispatchers.Default) {
            try {
                BlockPolicyRepository.refreshDailyLimitState(this@BlockingAccessibilityService, snapshot)
            } catch (_: Exception) {
                // Limit bookkeeping must never take the service down.
            } finally {
                limitRefreshRunning.set(false)
            }
        }
    }

    /** An app window other than the one in front: what it shows, and where it sits on the screen. */
    private class AppWindow(val snapshot: ForegroundSnapshot, val bounds: Rect)

    /**
     * Evaluates the window in front and every other visible app window. [eventSource]
     * is the node that raised the event, when there is one. Runs on the main thread.
     */
    private fun evaluate(eventSource: AccessibilityNodeInfo?) {
        val root = rootInActiveWindow ?: return
        val front = foregroundAppDetector.snapshotOf(root, frameOf(root), eventSource)
        refreshDailyLimitsInBackground(front)
        val policy = currentPolicy() ?: return
        decide(policy, front, otherAppWindows())
    }

    /**
     * The window in front gets the full-screen cover when it is blocked, and the cover
     * is lifted when it is allowed. Each other window the engine blocks gets a cover
     * over its own bounds only, so the window in front stays usable.
     */
    private fun decide(policy: BlockPolicyState, front: ForegroundSnapshot, others: List<AppWindow>) {
        // isGateVisible tells the engine to treat our own package as a transient
        // artifact of the gate, not a real switch (see IgnoreTransient).
        val isGateVisible = gateShownForPackage != null
        when (val decision = appBlockEngine.evaluate(front, policy, isGateVisible)) {
            is BlockDecision.BlockApp -> {
                windowCovers.hide()
                showOverlayForBlockedApp(decision)
                return
            }
            is BlockDecision.BlockUrl -> {
                windowCovers.hide()
                showOverlayForBlockedUrl(decision, front.packageName)
                return
            }
            // Our own gate is in front: the full-screen cover stays as it is.
            BlockDecision.IgnoreTransient -> Unit
            BlockDecision.Allow -> {
                gateShownForPackage = null
                appBlockingOverlay.hide()
            }
        }
        windowCovers.show(blockedBounds(policy, others, isGateVisible))
    }

    /** The bounds of the other app windows that the engine blocks. */
    private fun blockedBounds(
        policy: BlockPolicyState,
        others: List<AppWindow>,
        isGateVisible: Boolean,
    ): List<Rect> = others.mapNotNull { window ->
        when (appBlockEngine.evaluate(window.snapshot, policy, isGateVisible)) {
            is BlockDecision.BlockApp, is BlockDecision.BlockUrl -> window.bounds
            else -> null
        }
    }

    /**
     * The bounds of the window in front, on the screen. Read on each call, so a window
     * that was resized or rotated is never judged against the size the screen had when
     * the service connected. The screen is the fallback for a window that reports no
     * bounds.
     */
    private fun frameOf(root: AccessibilityNodeInfo): Rect {
        val bounds = Rect()
        root.getBoundsInScreen(bounds)
        if (!bounds.isEmpty) return bounds
        val metrics = resources.displayMetrics
        return Rect(0, 0, metrics.widthPixels, metrics.heightPixels)
    }

    /**
     * The other visible app windows, in split screen or picture-in-picture. The window
     * in front is left out: it is read from the root. Only application windows count,
     * so the overlays never do.
     */
    private fun otherAppWindows(): List<AppWindow> {
        val result = mutableListOf<AppWindow>()
        for (window in windows.orEmpty()) {
            try {
                if (window.type != AccessibilityWindowInfo.TYPE_APPLICATION || window.isActive) continue
                val root = window.root ?: continue
                try {
                    val bounds = Rect()
                    window.getBoundsInScreen(bounds)
                    if (bounds.isEmpty) continue
                    result.add(AppWindow(foregroundAppDetector.snapshotOf(root, bounds), bounds))
                } finally {
                    recycleNode(root)
                }
            } catch (_: Exception) {
                // A window that vanishes mid-read is simply not counted.
            } finally {
                recycleWindow(window)
            }
        }
        return result
    }

    // Nodes and windows must be recycled before API 33; the calls are no-ops after.
    @Suppress("DEPRECATION")
    private fun recycleNode(node: AccessibilityNodeInfo) {
        node.recycle()
    }

    @Suppress("DEPRECATION")
    private fun recycleWindow(window: AccessibilityWindowInfo) {
        window.recycle()
    }

    private fun showOverlayForBlockedApp(decision: BlockDecision.BlockApp) {
        val blockedPackage = decision.packageName.trim()
        if (blockedPackage.isEmpty()) return

        gateShownForPackage = blockedPackage
        appBlockingOverlay.show(decision)
    }

    private fun showOverlayForBlockedUrl(decision: BlockDecision.BlockUrl, browserPackageName: String?) {
        val blockedBrowserPackage = browserPackageName?.trim().orEmpty()
        if (blockedBrowserPackage.isEmpty()) return

        gateShownForPackage = blockedBrowserPackage
        appBlockingOverlay.show(decision, blockedBrowserPackage)
    }

    private fun registerPolicyListener() {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
            if (key != null && observedPolicyKeys.contains(key)) {
                onPolicyChanged()
            }
        }
        prefs.registerOnSharedPreferenceChangeListener(listener)
        prefsListener = listener
    }
}
