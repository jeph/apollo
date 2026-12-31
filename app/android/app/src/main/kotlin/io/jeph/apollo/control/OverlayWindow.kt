package io.jeph.apollo.control

import android.animation.TimeInterpolator
import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Region
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import android.view.animation.AccelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import androidx.core.view.doOnAttach
import androidx.core.view.updatePadding
import io.jeph.apollo.R
import io.jeph.apollo.assistant.LATCHING_FRAMES
import io.jeph.apollo.assistant.afterFrames
import io.jeph.apollo.assistant.awaitFrames
import io.jeph.apollo.overlay.coverCutout
import io.jeph.apollo.overlay.tryToAdd

private const val SLIDE_IN_MS = 200L
private const val SLIDE_OUT_MS = 150L

internal class OverlayWindow(
    context: Context,
    private val windows: WindowManager,
    private val drag: BarDrag?,
    private val onConfigurationChange: () -> Unit
) : SlidingBar {
    // Focusing a text field for Hermes makes Android highlight whatever has focus in any window.
    private val frame = Frame(context).apply {
        descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
        clipToPadding = false
    }
    private val content: View? get() = frame.getChildAt(0)
    private var onSettled: (() -> Unit)? = null

    /** Whether the screen shows the window in its place. */
    private var isSettled = false

    /** Room above and below the box, in which it slides across the edge of the screen. */
    private var margin = 0
    private var isEntering = false
    var box: ScreenArea? = null
        private set

    /** Where the content can be right now. */
    val reach: ScreenArea?
        get() {
            val box = box ?: return null
            if (content?.translationY == 0f) return box
            return box.copy(top = box.top - margin, bottom = box.bottom + margin)
        }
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
        title = context.getString(R.string.android_control_window)
        setFitInsetsTypes(0)
        coverCutout()
        // A window that is still sliding would be in the way of the next gesture.
        setCanPlayMoveAnimation(false)
    }

    /** Whether whatever is behind the window gets the touches on it. */
    val letsTouchesPass get() = params.flags and LayoutParams.FLAG_NOT_TOUCHABLE != 0

    fun shows(content: View) = content.parent === frame

    /** [edge] is the most that lies between the place of a box and the edge of the screen. */
    fun show(content: View, place: ScreenArea, edge: Int) {
        if (!shows(content)) {
            frame.removeAllViews()
            frame.addView(content)
        }
        if (box != place) move(place, edge)
    }

    private fun move(place: ScreenArea, margin: Int) {
        val isNew = box == null
        box = place
        this.margin = margin
        frame.updatePadding(top = margin, bottom = margin)
        params.x = place.left
        params.y = place.top - margin
        params.width = place.width
        params.height = place.height + 2 * margin
        if (isNew) {
            if (!windows.tryToAdd(frame, params)) box = null
        } else {
            windows.updateViewLayout(frame, params)
        }
        isSettled = false
        frame.afterFrames(LATCHING_FRAMES) { if (box === place) settle() }
        frame.limitTouchesTo(Rect(0, margin, place.width, margin + place.height))
    }

    /** Calls [action] once the screen shows the window in its place, unless it is hidden first. */
    fun whenSettled(action: () -> Unit) {
        if (isSettled) action() else onSettled = action
    }

    private fun settle() {
        isSettled = true
        val action = onSettled
        onSettled = null
        action?.invoke()
    }

    override fun slideIn(fromEdge: Boolean) {
        letTouchesPass(false)
        val content = content ?: return
        if (!fromEdge) return content.slide(0f, SLIDE_IN_MS, DecelerateInterpolator())
        content.translationY = offscreen()
        isEntering = true
        // A new window takes longer to appear than the first frames of the slide.
        frame.afterFrames(1) {
            if (isEntering) content.slide(0f, SLIDE_IN_MS, DecelerateInterpolator())
        }
    }

    override fun slideOut(onOut: () -> Unit) {
        isEntering = false
        letTouchesPass(true)
        val content = content ?: return onOut()
        content.slide(offscreen(), SLIDE_OUT_MS, AccelerateInterpolator(), onOut)
    }

    /** Across the edge that is nearer. */
    private fun offscreen(): Float {
        val box = box ?: return 0f
        val distance = (box.height + margin).toFloat()
        val middle = windows.maximumWindowMetrics.bounds.exactCenterY()
        return if (box.top + box.bottom < 2 * middle) -distance else distance
    }

    suspend fun <T> lettingPass(touch: suspend () -> T): T = try {
        letTouchesPass(true)
        frame.awaitFrames(LATCHING_FRAMES)
        touch()
    } finally {
        letTouchesPass(false)
    }

    private fun letTouchesPass(pass: Boolean) {
        if (letsTouchesPass == pass) return
        params.flags = params.flags xor LayoutParams.FLAG_NOT_TOUCHABLE
        if (box != null) windows.updateViewLayout(frame, params)
    }

    override fun remove() {
        onSettled = null
        isSettled = false
        isEntering = false
        content?.animate()?.cancel()
        if (box != null) windows.removeViewImmediate(frame)
        box = null
        letTouchesPass(false)
        frame.removeAllViews()
    }

    private inner class Frame(context: Context) : FrameLayout(context) {
        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            val drag = drag ?: return super.dispatchTouchEvent(event)
            val wasDragging = drag.isDragging && event.actionMasked != MotionEvent.ACTION_DOWN
            drag.follow(event)
            // The finger no longer presses the button that it may have come down on.
            if (drag.isDragging) event.action = MotionEvent.ACTION_CANCEL
            if (!wasDragging) super.dispatchTouchEvent(event)
            return true
        }

        override fun onConfigurationChanged(newConfig: Configuration) {
            super.onConfigurationChanged(newConfig)
            post { if (box != null) onConfigurationChange() }
        }
    }
}

private fun View.limitTouchesTo(area: Rect) =
    doOnAttach { it.rootSurfaceControl?.setTouchableRegion(Region(area)) }

private fun View.slide(
    to: Float,
    durationMs: Long,
    pace: TimeInterpolator,
    onEnd: (() -> Unit)? = null
) = animate().translationY(to).setDuration(durationMs).setInterpolator(pace)
    .withEndAction(onEnd).start()
