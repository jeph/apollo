package io.jeph.apollo.control

import android.animation.TimeInterpolator
import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Region
import android.os.Build
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import android.view.animation.AccelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresApi
import androidx.core.view.doOnAttach
import androidx.core.view.updatePadding
import io.jeph.apollo.R
import io.jeph.apollo.assistant.LATCHING_FRAMES
import io.jeph.apollo.assistant.afterFrames
import io.jeph.apollo.overlay.coverCutout

private const val SLIDE_IN_MS = 200L
private const val SLIDE_OUT_MS = 150L

@RequiresApi(Build.VERSION_CODES.S)
internal class OverlayWindow(
    context: Context,
    private val windows: WindowManager,
    private val onConfigurationChange: () -> Unit
) : SlidingBar {
    // Focusing a text field for Hermes makes Android highlight whatever has focus in any window.
    private val frame = Frame(context).apply {
        descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
        clipToPadding = false
    }
    private val content: View? get() = frame.getChildAt(0)
    private var onSettled: (() -> Unit)? = null

    /** Room above and below the box, in which it slides across the edge of the screen. */
    private var margin = 0
    private var isEntering = false
    var box: OverlayBox? = null
        private set

    /** Where the content can be right now. */
    val reach: OverlayBox?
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
        title = context.getString(R.string.phone_control_window)
        setFitInsetsTypes(0)
        coverCutout()
        if (movesAtOnce) setCanPlayMoveAnimation(false)
    }

    fun shows(content: View) = content.parent === frame

    /** [edge] is the most that lies between the place of a box and the edge of the screen. */
    fun show(content: View, place: OverlayBox, edge: Int) {
        if (!shows(content)) {
            frame.removeAllViews()
            frame.addView(content)
        }
        if (box != place) move(place, if (canLimitTouches) edge else 0)
    }

    private fun move(place: OverlayBox, margin: Int) {
        val previous = box
        box = place
        this.margin = margin
        frame.updatePadding(top = margin, bottom = margin)
        params.x = place.left
        params.y = place.top - margin
        params.width = place.width
        params.height = place.height + 2 * margin
        val stays = previous?.left == place.left && previous.top == place.top
        if (previous != null && (stays || movesAtOnce)) {
            windows.updateViewLayout(frame, params)
            awaitSettling()
        } else {
            // Android would slide a moved window, which then still is in the way of the next
            // gesture.
            if (previous != null) windows.removeViewImmediate(frame)
            add()
        }
        if (canLimitTouches) {
            frame.limitTouchesTo(
                Rect(0, margin, place.width, margin + place.height)
            )
        }
    }

    private fun add() = try {
        windows.addView(frame, params)
        awaitSettling()
    } catch (error: WindowManager.BadTokenException) {
        Log.w("OverlayWindow", "Android took the windows of phone control away", error)
        box = null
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

    private fun letTouchesPass(pass: Boolean) {
        val flags = if (pass) {
            params.flags or LayoutParams.FLAG_NOT_TOUCHABLE
        } else {
            params.flags and LayoutParams.FLAG_NOT_TOUCHABLE.inv()
        }
        if (params.flags == flags) return
        params.flags = flags
        if (box != null) windows.updateViewLayout(frame, params)
    }

    override fun removeAtOnce() {
        onSettled = null
        isEntering = false
        content?.animate()?.cancel()
        if (box != null) windows.removeViewImmediate(frame)
        box = null
        letTouchesPass(false)
        frame.removeAllViews()
    }

    private inner class Frame(context: Context) : FrameLayout(context) {
        override fun onConfigurationChanged(newConfig: Configuration) {
            super.onConfigurationChanged(newConfig)
            post { if (box != null) onConfigurationChange() }
        }
    }

    private companion object {
        val canLimitTouches
            @ChecksSdkIntAtLeast(api = Build.VERSION_CODES.TIRAMISU)
            get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

        val movesAtOnce
            @ChecksSdkIntAtLeast(api = Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
            get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private fun View.limitTouchesTo(area: Rect) =
    doOnAttach { it.rootSurfaceControl?.setTouchableRegion(Region(area)) }

private fun View.slide(
    to: Float,
    durationMs: Long,
    pace: TimeInterpolator,
    onEnd: (() -> Unit)? = null
) = animate().translationY(to).setDuration(durationMs).setInterpolator(pace)
    .withEndAction(onEnd).start()

internal fun Rect.toOverlayBox() = OverlayBox(left, top, right, bottom)

internal fun OverlayBox.toRect() = Rect(left, top, right, bottom)
