package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Resources
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.os.Build
import android.view.Display
import android.view.WindowInsets
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import androidx.annotation.RequiresApi

internal val OVERLAY_TYPE = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
    LayoutParams.TYPE_APPLICATION_OVERLAY
} else {
    // Lint's InlinedApi bars TYPE_APPLICATION_OVERLAY on API 24–25, which need TYPE_PHONE.
    @Suppress("DEPRECATION")
    LayoutParams.TYPE_PHONE
}

@get:RequiresApi(Build.VERSION_CODES.R)
internal val SAFE_AREA get() = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()

internal fun Context.overlayContext(): Context {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return this
    val displays = requireNotNull(getSystemService(DisplayManager::class.java))
    val display = requireNotNull(displays.getDisplay(Display.DEFAULT_DISPLAY))
    return createDisplayContext(display).createWindowContext(OVERLAY_TYPE, null)
}

internal fun WindowManager.safeArea(resources: Resources): Rect {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
        val metrics = resources.displayMetrics
        return Rect(0, 0, metrics.widthPixels, metrics.heightPixels)
    }
    val metrics = currentWindowMetrics
    val insets = metrics.windowInsets.getInsetsIgnoringVisibility(SAFE_AREA)
    return Rect(metrics.bounds).apply {
        left += insets.left
        top += insets.top
        right -= insets.right
        bottom -= insets.bottom
    }
}
