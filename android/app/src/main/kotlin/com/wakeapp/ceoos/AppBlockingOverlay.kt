package com.wakeapp.ceoos

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Fullscreen, opaque app-block cover.
 *
 * Uses TYPE_ACCESSIBILITY_OVERLAY for speed + reliability (no Activity launch,
 * the view stays attached and hidden between blocks so showing it again is a
 * single visibility flip, not a re-inflate). It is fully opaque and absorbs
 * every touch and key event while shown: nothing underneath is reachable.
 * The only two ways out are system Back/Home (treated like quitting an app)
 * or tapping one of the two action buttons.
 *
 * No "display over other apps" permission is needed: an accessibility overlay
 * is drawn on behalf of the accessibility service, which is already granted.
 */
class AppBlockingOverlay(
    private val service: AccessibilityService,
    private val scope: CoroutineScope,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val windowManager = service.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val packageManager: PackageManager = service.packageManager
    private val audioManager = service.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    // Transient focus: a media player that respects audio focus pauses under the
    // cover, and gets its audio back when the cover goes.
    private val audioFocusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                .build(),
        )
        .setOnAudioFocusChangeListener { }
        .build()

    @Volatile
    private var holdingAudioFocus: Boolean = false

    @Volatile
    private var attached: Boolean = false

    @Volatile
    private var visibleForPackage: String? = null

    private val appLabelCache = mutableMapOf<String, String>()

    // Lifted from the app's own dark glass theme (AppColors / GlassCard in lib/)
    // so the native cover reads as part of the same app, not a system dialog.
    private val colorBgTop = Color.parseColor("#FF11141B")
    private val colorBgBottom = Color.parseColor("#FF060709")
    private val colorAccent = Color.parseColor("#FFFFA84D")
    private val colorAccentDeep = Color.parseColor("#FFFF7A3D")
    private val colorOnAccent = Color.parseColor("#FF1A1408")
    private val colorLabel = Color.parseColor("#FFF5F7FA")
    private val colorSecondaryLabel = Color.parseColor("#FFA9B1C0")
    private val colorGlassSurface = Color.parseColor("#17FFFFFF")
    private val colorGlassBorder = Color.parseColor("#26FFFFFF")

    private val rootView: FrameLayout = FrameLayout(service).apply {
        background = GradientDrawable(
            GradientDrawable.Orientation.TOP_BOTTOM,
            intArrayOf(colorBgTop, colorBgBottom),
        )
        isClickable = true
        isFocusable = true
        isFocusableInTouchMode = true
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
        // Absorb every touch so nothing underneath is reachable while shown.
        setOnTouchListener { _, _ -> true }
        // System Back should behave like quitting the blocked app, not get
        // swallowed by our window doing nothing.
        setOnKeyListener { _, keyCode, event ->
            if (keyCode == KeyEvent.KEYCODE_BACK && event.action == KeyEvent.ACTION_UP) {
                service.performGlobalAction(AccessibilityService.GLOBAL_ACTION_BACK)
                hide()
                true
            } else {
                false
            }
        }
    }

    private val heroOrb: TextView
    private val kickerView: TextView
    private val titleView: TextView
    private val subtitleView: TextView
    private val primaryButton: TextView
    private val secondaryButton: TextView

    init {
        val column = LinearLayout(service).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { gravity = Gravity.CENTER }
            setPadding(dp(28), dp(28), dp(28), dp(28))
        }

        val orbSize = dp(92)
        heroOrb = TextView(service).apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 38f)
            text = HERO_LOCK
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#2A1D1200"))
                setStroke(dp(1), Color.parseColor("#4DFFA84D"))
            }
        }

        kickerView = TextView(service).apply {
            gravity = Gravity.CENTER
            setTextColor(colorAccent)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            letterSpacing = 0.16f
            typeface = Typeface.DEFAULT_BOLD
            text = "BLOCKED"
        }

        titleView = TextView(service).apply {
            gravity = Gravity.CENTER
            textAlignment = View.TEXT_ALIGNMENT_CENTER
            setTextColor(colorLabel)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
            setLineSpacing(0f, 1.12f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            text = "This app is blocked"
        }

        subtitleView = TextView(service).apply {
            gravity = Gravity.CENTER
            textAlignment = View.TEXT_ALIGNMENT_CENTER
            setTextColor(colorSecondaryLabel)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            setLineSpacing(0f, 1.3f)
            text = "WakeApp is preventing access right now."
        }

        primaryButton = pillButton(
            text = "Return to Home",
            textColor = colorOnAccent,
            fillColors = intArrayOf(colorAccent, colorAccentDeep),
            strokeColor = null,
        ) {
            service.performGlobalAction(AccessibilityService.GLOBAL_ACTION_HOME)
            hide()
        }

        secondaryButton = pillButton(
            text = "Open WakeApp",
            textColor = colorLabel,
            fillColors = intArrayOf(colorGlassSurface, colorGlassSurface),
            strokeColor = colorGlassBorder,
        ) {
            openWakeApp()
            hide()
        }

        column.addView(heroOrb, LinearLayout.LayoutParams(orbSize, orbSize))
        column.addView(space(dp(20)))
        column.addView(kickerView, matchWidthWrap())
        column.addView(space(dp(10)))
        column.addView(titleView, matchWidthWrap())
        column.addView(space(dp(10)))
        column.addView(subtitleView, matchWidthWrap())
        column.addView(space(dp(32)))
        column.addView(primaryButton, matchWidthWrap())
        column.addView(space(dp(12)))
        column.addView(secondaryButton, matchWidthWrap())

        rootView.addView(column)
    }

    fun show(decision: BlockDecision.BlockApp) {
        val targetPackage = decision.packageName.trim()
        if (targetPackage.isEmpty()) return
        mainHandler.post {
            ensureAttached()
            visibleForPackage = targetPackage
            updateTexts(targetPackage, decision.reason)
            reveal()
        }
        resolveAppLabelAsync(targetPackage, decision.reason)
    }

    fun show(decision: BlockDecision.BlockUrl, browserPackageName: String) {
        val targetPackage = browserPackageName.trim()
        if (targetPackage.isEmpty()) return
        mainHandler.post {
            ensureAttached()
            visibleForPackage = targetPackage
            updateTextsForUrl(decision.target, decision.reason)
            reveal()
        }
    }

    fun hide() {
        mainHandler.post {
            visibleForPackage = null
            if (attached) {
                rootView.visibility = View.GONE
            }
            releaseAudioFocus()
        }
    }

    fun detach() {
        mainHandler.post {
            visibleForPackage = null
            releaseAudioFocus()
            if (!attached) return@post
            try {
                windowManager.removeViewImmediate(rootView)
            } catch (_: Exception) {
            } finally {
                attached = false
            }
        }
    }

    /** No entrance animation on purpose: the cover must read as already
     * there, not as something that pops up after the blocked app flashes. */
    private fun reveal() {
        if (!attached) return
        rootView.visibility = View.VISIBLE
        rootView.requestFocus()
        holdAudioFocus()
    }

    private fun holdAudioFocus() {
        if (holdingAudioFocus) return
        audioManager.requestAudioFocus(audioFocusRequest)
        holdingAudioFocus = true
    }

    private fun releaseAudioFocus() {
        if (!holdingAudioFocus) return
        audioManager.abandonAudioFocusRequest(audioFocusRequest)
        holdingAudioFocus = false
    }

    private fun ensureAttached() {
        if (attached) return
        rootView.visibility = View.GONE
        try {
            windowManager.addView(rootView, overlayLayoutParams())
            attached = true
        } catch (_: Exception) {
            // This runs inside a bare Handler.post with no crash guard of its
            // own - an uncaught WindowManager failure here (bad token,
            // OEM-specific overlay rejection, etc.) would take down the whole
            // process, silently disabling the accessibility service and with
            // it every kind of blocking, not just the overlay. Fail quiet
            // instead: leave attached=false so the next show() call retries.
        }
    }

    private fun overlayLayoutParams(): WindowManager.LayoutParams {
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1) {
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        // Deliberately no FLAG_NOT_TOUCHABLE / FLAG_NOT_FOCUSABLE: this window
        // must be touchable and focusable so it intercepts everything
        // (touches, Back) while it covers the blocked app. Visual opacity
        // comes from rootView's own fully-opaque background, not from the
        // pixel format below - PixelFormat.TRANSLUCENT is what a
        // TYPE_ACCESSIBILITY_OVERLAY window normally uses; OPAQUE has been
        // observed to make some OEM WindowManager implementations reject
        // addView() outright, which would crash this whole service.
        val flags = (
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
            )
        return WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            type,
            flags,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
    }

    // The texts follow the app language stored by syncScreenTimeLanguage, the same
    // way the notifications do. The app wording mirrors the iOS shield where iOS has
    // one ("Time's up", "reached today's WakeApp limit").
    private fun updateTexts(targetPackage: String, reason: String) {
        val appName = appLabelCache[targetPackage] ?: targetPackage.substringAfterLast('.')
        val french = BlockingNotifications.isFrench(service)
        updateButtonLabels(french)
        when (reason) {
            "daily_limit" -> {
                heroOrb.text = HERO_HOURGLASS
                kickerView.text = if (french) "LIMITE DU JOUR" else "DAILY LIMIT"
                titleView.text = if (french) "Temps écoulé" else "Time's up"
                subtitleView.text = if (french) {
                    "“$appName” a atteint la limite du jour dans WakeApp. Prends une respiration, puis choisis."
                } else {
                    "“$appName” reached today's WakeApp limit. Take a breath, then choose."
                }
            }
            "blackout" -> {
                heroOrb.text = HERO_MOON
                kickerView.text = "BLACKOUT"
                titleView.text = if (french) "L'accès à $appName est bloqué" else "$appName is blocked"
                subtitleView.text = if (french) {
                    "Cette app reste bloquée pendant Blackout, pour que tu restes loin des distractions."
                } else {
                    "This app stays locked while Blackout is active so you can stay fully off distractions."
                }
            }
            "scheduled_pause" -> {
                heroOrb.text = HERO_PAUSE
                kickerView.text = if (french) "PAUSE PLANIFIÉE" else "SCHEDULED PAUSE"
                titleView.text = if (french) "L'accès à $appName est bloqué" else "$appName is blocked"
                subtitleView.text = if (french) {
                    "Cette app n'est pas disponible pendant la pause que tu as prévue dans WakeApp."
                } else {
                    "This app is unavailable during the pause window you planned in WakeApp."
                }
            }
            else -> {
                heroOrb.text = HERO_LOCK
                kickerView.text = if (french) "BLOQUÉE" else "BLOCKED"
                titleView.text = if (french) "L'accès à $appName est bloqué" else "$appName is blocked"
                subtitleView.text = if (french) {
                    "Cette app est dans ta liste de blocage WakeApp. Ouvre WakeApp pour changer la sélection."
                } else {
                    "This app is on your blocked list in WakeApp. Open WakeApp to change the selection."
                }
            }
        }
    }

    private fun updateTextsForUrl(domain: String, reason: String) {
        val french = BlockingNotifications.isFrench(service)
        updateButtonLabels(french)
        when (reason) {
            "daily_limit" -> {
                heroOrb.text = HERO_HOURGLASS
                kickerView.text = if (french) "LIMITE DU JOUR" else "DAILY LIMIT"
                titleView.text = if (french) "Temps écoulé" else "Time's up"
                subtitleView.text = if (french) {
                    "“$domain” a atteint la limite du jour dans WakeApp. Prends une respiration, puis choisis."
                } else {
                    "“$domain” reached today's WakeApp limit. Take a breath, then choose."
                }
            }
            // The adult filter names no site on screen: the domain stays out of it.
            "adult_content" -> {
                heroOrb.text = HERO_LOCK
                kickerView.text = if (french) "FILTRE ADULTE" else "ADULT FILTER"
                titleView.text = if (french) "Contenu adulte bloqué" else "Adult content blocked"
                subtitleView.text = if (french) {
                    "Le filtre adulte de WakeApp est activé. Éloigne-toi."
                } else {
                    "The WakeApp adult filter is on. Step away."
                }
            }
            else -> {
                heroOrb.text = HERO_GLOBE
                kickerView.text = if (french) "SITE BLOQUÉ" else "BLOCKED WEBSITE"
                titleView.text = if (french) "Site bloqué" else "Blocked site"
                subtitleView.text = if (french) {
                    "“$domain” est dans ta liste de blocage WakeApp. Éloigne-toi."
                } else {
                    "“$domain” is on your WakeApp block list. Step away."
                }
            }
        }
    }

    private fun updateButtonLabels(french: Boolean) {
        primaryButton.text = if (french) "Retour à l'accueil" else "Return to Home"
        secondaryButton.text = if (french) "Ouvrir WakeApp" else "Open WakeApp"
    }

    private fun resolveAppLabelAsync(targetPackage: String, reason: String) {
        if (appLabelCache.containsKey(targetPackage)) return
        scope.launch(Dispatchers.Default) {
            val label = withContext(Dispatchers.Default) {
                try {
                    val appInfo = packageManager.getApplicationInfo(targetPackage, 0)
                    packageManager.getApplicationLabel(appInfo)?.toString()?.trim().orEmpty()
                } catch (_: Exception) {
                    ""
                }
            }.ifEmpty { targetPackage.substringAfterLast('.') }

            appLabelCache[targetPackage] = label
            mainHandler.post {
                if (visibleForPackage == targetPackage) {
                    updateTexts(targetPackage, reason)
                }
            }
        }
    }

    private fun openWakeApp() {
        val launchIntent = packageManager.getLaunchIntentForPackage(service.packageName)?.apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION,
            )
        } ?: return
        try {
            service.startActivity(launchIntent)
        } catch (_: Exception) {
        }
    }

    private fun pillButton(
        text: String,
        textColor: Int,
        fillColors: IntArray,
        strokeColor: Int?,
        onClick: () -> Unit,
    ): TextView {
        return TextView(service).apply {
            gravity = Gravity.CENTER
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setPadding(dp(20), dp(17), dp(20), dp(17))
            isClickable = true
            isFocusable = true
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, fillColors).apply {
                cornerRadius = dp(18).toFloat()
                strokeColor?.let { setStroke(dp(1), it) }
            }
            this.text = text
            setOnClickListener { onClick() }
        }
    }

    private fun space(heightPx: Int): View {
        return View(service).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                heightPx,
            )
        }
    }

    private fun matchWidthWrap(): LinearLayout.LayoutParams {
        return LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        )
    }

    private fun dp(value: Int): Int {
        return (value * service.resources.displayMetrics.density).toInt()
    }

    private companion object {
        const val HERO_LOCK = "🔒"
        const val HERO_HOURGLASS = "⏳"
        const val HERO_MOON = "🌙"
        const val HERO_PAUSE = "⏸️"
        const val HERO_GLOBE = "🌐"
    }
}
