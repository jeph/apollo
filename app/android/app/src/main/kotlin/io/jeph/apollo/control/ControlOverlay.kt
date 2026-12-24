package io.jeph.apollo.control

import android.content.Context
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.ContextThemeWrapper
import android.view.MotionEvent
import android.view.View.MeasureSpec
import android.view.WindowManager
import androidx.annotation.RequiresApi
import io.jeph.apollo.R
import io.jeph.apollo.overlay.safeArea
import kotlin.math.roundToInt

private const val MARGIN_DP = 8
private const val MAX_WIDTH_DP = 360

internal interface ControlOverlayListener {
    fun onStop()

    fun onResume()

    fun onUserTouched()
}

/** What floats over other apps while Hermes controls the phone. Main thread only. */
@RequiresApi(Build.VERSION_CODES.S)
internal class ControlOverlay(
    private val context: Context,
    private val windows: WindowManager,
    private val bubbles: () -> List<Rect>,
    private val isSheetOpen: () -> Boolean,
    private val listener: ControlOverlayListener
) {
    /** Tell it when a gesture or click of Apollo starts and ends, or it counts as the user's. */
    val ownGesture = OwnGesture(SystemClock::uptimeMillis)
    val touches = TouchWatch(context, windows, ::touched)
    private val window = OverlayWindow(context, windows, ::rebuild)
    private var status: ControlStatus? = null
        set(value) {
            field = value
            render()
        }
    private var pill: ControlPill? = null
    private var avoided: Rect? = null
    private val density get() = context.resources.displayMetrics.density
    private val margin get() = (MARGIN_DP * density).roundToInt()
    private val area get() = windows.safeArea(context.resources).toOverlayBox().grownBy(-margin)
    private val width get() = area.width.coerceAtMost((MAX_WIDTH_DP * density).roundToInt())

    /** Where the overlay is on the display, or null while nothing is shown. */
    val bounds get() = window.box?.run { Rect(left, top, right, bottom) }

    fun showStep(text: String) {
        status = ControlStatus.Step(plainLabel(text))
    }

    fun showPaused() {
        status = ControlStatus.Paused
    }

    fun hide() {
        avoided = null
        status = null
    }

    /**
     * Keeps clear of [target] from now on, as far as the screen has room. [onMoved] is called once
     * a gesture there no longer reaches the overlay, unless the overlay is hidden first.
     */
    fun moveAwayFrom(target: Rect, onMoved: () -> Unit) {
        avoided = Rect(target)
        place()
        if (window.box == null) onMoved() else window.whenSettled(onMoved)
    }

    private fun rebuild() {
        pill = null
        avoided = null
        render()
    }

    private fun render() {
        val shown = status ?: return window.hide()
        val themed = ContextThemeWrapper(context, R.style.NormalTheme)
        val pill = pill ?: ControlPill(themed, listener).also { pill = it }
        pill.show(shown, width)
        place()
    }

    private fun place() {
        val content = pill?.view?.takeIf { status != null } ?: return
        val area = area
        content.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(area.height, MeasureSpec.AT_MOST)
        )
        val left = area.left + (area.width - width) / 2
        val top = window.box?.top?.takeIf { window.shows(content) } ?: area.top
        val box = placeOverlay(
            wanted = OverlayBox(left, top, left + width, top + content.measuredHeight),
            area = area,
            avoided = (bubbles() + listOfNotNull(avoided)).map { it.toOverlayBox().grownBy(margin) }
        )
        window.show(content, box)
    }

    private fun touched(event: MotionEvent) {
        if (isSheetOpen()) return
        // Android only tells where a touch was if it was on another window of Apollo.
        val onApollo = (bubbles() + listOfNotNull(bounds))
            .any { it.contains(event.rawX.toInt(), event.rawY.toInt()) }
        // Android gives gestures and clicks of accessibility services no tool, unlike fingers.
        val isOwn = event.getToolType(0) == MotionEvent.TOOL_TYPE_UNKNOWN &&
            ownGesture.made(event.eventTime)
        if (!onApollo && !isOwn) listener.onUserTouched()
    }
}
