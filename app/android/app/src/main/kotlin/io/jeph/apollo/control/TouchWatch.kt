package io.jeph.apollo.control

import android.content.Context
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import io.jeph.apollo.R
import io.jeph.apollo.overlay.tryToAdd

/** Notices every touch of the screen without taking any. One clear pixel, so no picture has it. */
internal class TouchWatch(
    context: Context,
    private val windows: WindowManager,
    private val onTouch: (MotionEvent) -> Unit
) {
    private val view = object : View(context) {
        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            if (event.actionMasked == MotionEvent.ACTION_OUTSIDE) onTouch(event)
            return true
        }
    }
    private val params = LayoutParams(
        1,
        1,
        LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        LayoutParams.FLAG_NOT_FOCUSABLE or
            LayoutParams.FLAG_NOT_TOUCHABLE or
            LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or
            LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            LayoutParams.FLAG_LAYOUT_NO_LIMITS,
        PixelFormat.TRANSLUCENT
    ).apply {
        gravity = Gravity.TOP or Gravity.START
        title = context.getString(R.string.android_control_window)
        setFitInsetsTypes(0)
    }
    private var isWatching = false

    fun watch(on: Boolean) {
        if (isWatching == on) return
        isWatching = if (on) windows.tryToAdd(view, params) else remove()
    }

    private fun remove(): Boolean {
        windows.removeViewImmediate(view)
        return false
    }
}
