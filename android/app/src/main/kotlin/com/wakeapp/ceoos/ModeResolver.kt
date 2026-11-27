package com.wakeapp.ceoos

/**
 * Packages no mode ever blocks: the system's own screens that the user needs to
 * grant or dismiss anything, the keyboard, the home screen, Settings and WakeApp itself.
 */
object ModeResolver {
    private val systemSurfacePackages = setOf(
        "android",
        "com.android.systemui",
        "com.google.android.permissioncontroller",
        "com.android.permissioncontroller",
        "com.google.android.packageinstaller",
        "com.android.packageinstaller",
    )

    fun isSystemExemptPackage(packageName: String?, state: BlockPolicyState): Boolean {
        if (packageName.isNullOrBlank()) return true
        if (packageName == state.wakePackageName) return true
        // Settings is named here, not left to the home screen list: the system can list it
        // as a home screen through its fallback home activity, which would be an accident.
        // Settings stays reachable in every mode, since it is where the service is switched
        // off, and Google Play's accessibility policy forbids blocking that.
        if (packageName == SystemPackages.settingsPackage) return true
        if (state.homePackages.contains(packageName)) return true
        return isSystemSurface(packageName)
    }

    /** The keyboard and the system's own screens. The screen-time figure leaves them out too. */
    fun isSystemSurface(packageName: String): Boolean {
        if (systemSurfacePackages.contains(packageName)) return true
        return packageName.startsWith("com.google.android.inputmethod") ||
            packageName.startsWith("com.android.inputmethod")
    }
}
