package com.wakeapp.ceoos

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.util.TypedValue
import android.view.Gravity
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView

/**
 * Opaque covers over the bounds of blocked app windows that are not the one in front:
 * a picture-in-picture window, a floating window, the other half of a split screen.
 *
 * The full-screen cover of [AppBlockingOverlay] is for the window in front only. These
 * cover just the blocked window's own rectangle, so the window in front (WakeApp, an
 * essential app, any allowed app) stays visible and usable.
 *
 * A cover absorbs the touches on its own rectangle and never takes the focus, so the
 * keys still go to the window in front. Touches outside the rectangle are not
 * intercepted: they reach the windows behind it.
 */
class WindowBlockCovers(private val service: AccessibilityService) {
    private val windowManager = service.getSystemService(Context.WINDOW_SERVICE) as WindowManager

    // One cover per blocked window, in the order the windows were given.
    private val covers = mutableListOf<Cover>()

    private class Cover(val view: FrameLayout, var bounds: Rect)

    /**
     * Makes the covers match [blocked]: a cover for each rectangle, moved or resized
     * when its window moves, and the surplus ones removed.
     */
    fun show(blocked: List<Rect>) {
        // Empty rectangles are dropped first: covers are matched to rectangles by index.
        val rectangles = blocked.filterNot { it.isEmpty }
        while (covers.size > rectangles.size) {
            removeCover(covers.removeAt(covers.lastIndex))
        }
        rectangles.forEachIndexed { index, bounds ->
            if (index < covers.size) {
                moveCover(covers[index], bounds)
            } else {
                addCover(bounds)?.let { covers.add(it) }
            }
        }
    }

    fun hide() {
        covers.forEach { removeCover(it) }
        covers.clear()
    }

    fun detach() = hide()

    private fun moveCover(cover: Cover, bounds: Rect) {
        if (cover.bounds == bounds) return
        cover.bounds = Rect(bounds)
        try {
            windowManager.updateViewLayout(cover.view, layoutParams(bounds))
        } catch (_: Exception) {
            // The window vanished between the read and the move: the next evaluation
            // sees it gone and removes the cover.
        }
    }

    // Fails quiet, as the full-screen cover does: a WindowManager refusal must not take
    // the service down with it. The next evaluation retries.
    private fun addCover(bounds: Rect): Cover? {
        val view = coverView()
        return try {
            windowManager.addView(view, layoutParams(bounds))
            Cover(view, Rect(bounds))
        } catch (_: Exception) {
            null
        }
    }

    private fun removeCover(cover: Cover) {
        try {
            windowManager.removeViewImmediate(cover.view)
        } catch (_: Exception) {
            // Already gone with its window.
        }
    }

    private fun coverView(): FrameLayout = FrameLayout(service).apply {
        // Same dark as the top of the full-screen cover, so the two read as one.
        setBackgroundColor(Color.parseColor("#FF11141B"))
        isClickable = true
        setOnTouchListener { _, _ -> true }
        val lock = TextView(service).apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
            text = "🔒"
        }
        addView(
            lock,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER,
            ),
        )
    }

    private fun layoutParams(bounds: Rect): WindowManager.LayoutParams =
        WindowManager.LayoutParams(
            bounds.width(),
            bounds.height(),
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            // Not focusable: the window in front keeps the keys and the Back key.
            // Not touch-modal: a touch outside this rectangle still reaches the window
            // behind it, so only the blocked window is walled off.
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = bounds.left
            y = bounds.top
        }
}
