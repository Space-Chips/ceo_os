package com.wakeapp.ceoos

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Drops the cached package roles and the picker's icons when an app is added, replaced
 * or removed, or when the next alarm changes, so the next evaluation sees the new home
 * screen, dialer, calendar or alarm app, and the picker shows the new icons.
 *
 * Registered by [BlockingAccessibilityService] while it runs, not in the
 * manifest: since Android 8 a manifest receiver no longer gets these broadcasts.
 */
class SystemPackageChangeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SystemPackages.invalidate()
        AppIconCache.clear()
        BlockingAccessibilityService.requestImmediateEvaluation()
    }
}
