package io.jeph.apollo.overlay

import android.content.Context
import android.content.res.Resources
import android.graphics.PixelFormat
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.os.Build
import android.view.Display
import android.view.Gravity
import android.view.View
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

/** A window of its own size over other apps, placed inside the safe area. */
internal fun floatingWindow(type: Int) = LayoutParams(
    type,
    LayoutParams.FLAG_NOT_FOCUSABLE or LayoutParams.FLAG_HARDWARE_ACCELERATED,
    PixelFormat.TRANSLUCENT
).apply {
    gravity = Gravity.getAbsoluteGravity(Gravity.TOP or Gravity.START, View.LAYOUT_DIRECTION_LTR)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        setCanPlayMoveAnimation(false)
    }
}

internal fun LayoutParams.fitSafeArea() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
    setFitInsetsTypes(SAFE_AREA)
    setFitInsetsIgnoringVisibility(true)
}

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

internal val View.boundsOnScreen: Rect
    get() {
        val corner = IntArray(2)
        getLocationOnScreen(corner)
        return Rect(corner[0], corner[1], corner[0] + width, corner[1] + height)
    }
