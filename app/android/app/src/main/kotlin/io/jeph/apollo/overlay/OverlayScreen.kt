package io.jeph.apollo.overlay

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.util.Log
import android.view.Display
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.view.WindowManager.LayoutParams

internal const val OVERLAY_TYPE = LayoutParams.TYPE_APPLICATION_OVERLAY

internal val SAFE_AREA get() = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()

/** A window of its own size over other apps, placed inside the safe area. */
internal fun floatingWindow() = LayoutParams(
    OVERLAY_TYPE,
    LayoutParams.FLAG_NOT_FOCUSABLE or LayoutParams.FLAG_HARDWARE_ACCELERATED,
    PixelFormat.TRANSLUCENT
).apply {
    gravity = Gravity.getAbsoluteGravity(Gravity.TOP or Gravity.START, View.LAYOUT_DIRECTION_LTR)
    setCanPlayMoveAnimation(false)
    setFitInsetsTypes(SAFE_AREA)
    setFitInsetsIgnoringVisibility(true)
}

internal fun Context.overlayContext(): Context {
    val displays = requireNotNull(getSystemService(DisplayManager::class.java))
    val display = requireNotNull(displays.getDisplay(Display.DEFAULT_DISPLAY))
    return createDisplayContext(display).createWindowContext(OVERLAY_TYPE, null)
}

/** Returns false if Android doesn't let Apollo show the window now. */
internal fun WindowManager.tryToAdd(view: View, params: LayoutParams): Boolean = try {
    addView(view, params)
    true
} catch (error: WindowManager.BadTokenException) {
    Log.w("OverlayScreen", "Android rejected the window", error)
    false
} catch (error: WindowManager.InvalidDisplayException) {
    Log.w("OverlayScreen", "Android removed the display", error)
    false
} catch (error: SecurityException) {
    Log.w("OverlayScreen", "Android denied overlay access", error)
    false
}

internal fun WindowManager.safeArea(): Rect {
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
