package io.jeph.apollo.control

import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import android.widget.FrameLayout
import androidx.annotation.RequiresApi
import androidx.core.view.doOnPreDraw
import io.jeph.apollo.R
import io.jeph.apollo.assistant.LATCHING_FRAMES
import io.jeph.apollo.assistant.afterFrames
import io.jeph.apollo.overlay.coverCutout

@RequiresApi(Build.VERSION_CODES.S)
internal class OverlayWindow(
    context: Context,
    private val windows: WindowManager,
    private val onConfigurationChange: () -> Unit
) {
    private val frame = Frame(context)
    private val guard = AnswerGuard()
    private var guarded = false
    private var onSettled: (() -> Unit)? = null
    var box: OverlayBox? = null
        private set
    private val params = LayoutParams(
        LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        LayoutParams.FLAG_NOT_FOCUSABLE or
            LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            LayoutParams.FLAG_LAYOUT_NO_LIMITS or
            LayoutParams.FLAG_HARDWARE_ACCELERATED,
        PixelFormat.TRANSLUCENT
    ).apply {
        gravity =
            Gravity.getAbsoluteGravity(Gravity.TOP or Gravity.START, View.LAYOUT_DIRECTION_LTR)
        title = context.getString(R.string.phone_control_window)
        setFitInsetsTypes(0)
        coverCutout()
    }

    fun shows(content: View) = content.parent === frame

    /** Returns false if Android has already taken the accessibility service's windows away. */
    fun show(content: View, place: OverlayBox, guardAnswers: Boolean): Boolean {
        if (!shows(content)) {
            frame.removeAllViews()
            frame.addView(content)
            guarded = guardAnswers
            awaitAppearance()
        }
        return box == place || move(place)
    }

    private fun move(place: OverlayBox): Boolean {
        val previous = box
        box = place
        params.x = place.left
        params.y = place.top
        params.width = place.width
        params.height = place.height
        if (previous?.left == place.left && previous.top == place.top) {
            windows.updateViewLayout(frame, params)
            return true
        }
        // Android would slide a moved window, which then is still in the way of the next gesture.
        if (previous != null) windows.removeViewImmediate(frame)
        return add()
    }

    private fun add(): Boolean {
        try {
            windows.addView(frame, params)
        } catch (error: WindowManager.BadTokenException) {
            Log.w("OverlayWindow", "Android rejected the phone control window", error)
            box = null
            return false
        }
        awaitAppearance()
        awaitSettling()
        return true
    }

    private fun awaitAppearance() {
        guard.appearing()
        frame.doOnPreDraw { guard.appeared(SystemClock.uptimeMillis()) }
    }

    /** Calls [action] once the screen shows the window in its place, unless it is hidden first. */
    fun whenSettled(action: () -> Unit) {
        onSettled = action
        awaitSettling()
    }

    private fun awaitSettling() {
        val action = onSettled ?: return
        frame.afterFrames(LATCHING_FRAMES) {
            if (onSettled !== action) return@afterFrames
            onSettled = null
            action()
        }
    }

    fun hide() {
        onSettled = null
        if (box != null) windows.removeViewImmediate(frame)
        box = null
        frame.removeAllViews()
    }

    private inner class Frame(context: Context) : FrameLayout(context) {
        override fun dispatchTouchEvent(event: MotionEvent): Boolean =
            (guarded && !accepts(event)) || super.dispatchTouchEvent(event)

        private fun accepts(event: MotionEvent): Boolean {
            val covered = MotionEvent.FLAG_WINDOW_IS_OBSCURED or
                MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED
            return guard.accepts(event.downTime, obscured = event.flags and covered != 0)
        }

        override fun onConfigurationChanged(newConfig: Configuration) {
            super.onConfigurationChanged(newConfig)
            post { if (box != null) onConfigurationChange() }
        }
    }
}

internal fun Rect.toOverlayBox() = OverlayBox(left, top, right, bottom)
