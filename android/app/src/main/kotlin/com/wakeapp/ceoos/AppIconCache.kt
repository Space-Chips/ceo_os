package com.wakeapp.ceoos

import android.content.Context
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap

/**
 * The launcher icons the app picker shows, as small PNGs. Encoding an icon is what
 * makes listing the apps slow, so each icon is encoded once and kept until the
 * installed packages change (see [clear], called from SystemPackageChangeReceiver).
 * Callers run on a background thread: this never touches the main thread.
 */
object AppIconCache {
    // The picker draws an icon at 48 dp: 96 px covers a 2x screen, and a bigger icon
    // would only cost memory and encoding time.
    private const val iconSizePx = 96

    private val icons = ConcurrentHashMap<String, ByteArray>()

    /**
     * The PNG of the app's icon, or null when it cannot be drawn. One icon that fails
     * leaves that app without a picture, and never fails the whole list.
     */
    fun pngFor(context: Context, info: ResolveInfo): ByteArray? {
        val packageName = info.activityInfo?.packageName?.trim().orEmpty()
        if (packageName.isEmpty()) return null
        icons[packageName]?.let { return it }
        val drawable = loadIconOrNull(context, info) ?: return null
        val encoded = encode(drawable) ?: return null
        icons[packageName] = encoded
        return encoded
    }

    /** Drops every icon: the installed packages changed, so an icon may have changed too. */
    fun clear() {
        icons.clear()
    }

    private fun loadIconOrNull(context: Context, info: ResolveInfo): Drawable? = try {
        info.loadIcon(context.packageManager)
    } catch (_: Exception) {
        null
    }

    private fun encode(drawable: Drawable): ByteArray? = try {
        val bitmap = Bitmap.createBitmap(iconSizePx, iconSizePx, Bitmap.Config.ARGB_8888)
        try {
            drawable.setBounds(0, 0, iconSizePx, iconSizePx)
            drawable.draw(Canvas(bitmap))
            ByteArrayOutputStream().use { stream ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                stream.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
    } catch (_: Exception) {
        null
    }
}
