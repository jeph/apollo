package io.jeph.apollo.control

import android.content.Context
import android.graphics.Rect
import android.os.SystemClock
import android.view.ContextThemeWrapper
import android.view.MotionEvent
import android.view.View.MeasureSpec
import android.view.WindowManager
import androidx.annotation.StringRes
import io.jeph.apollo.R
import io.jeph.apollo.overlay.safeArea
import kotlin.coroutines.resume
import kotlin.math.roundToInt
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

internal const val MAX_OVERLAY_WIDTH_DP = 384
private const val FINGER = 24

internal interface ControlOverlayListener {
    fun onStop()

    fun onResume()

    fun onUserTouched()
}

/** What floats over other apps while Hermes or Pilot controls the device. Main thread only. */
internal class ControlOverlay(
    private val context: Context,
    private val windows: WindowManager,
    private val bubbles: () -> List<Rect>,
    private val isSheetOpen: () -> Boolean,
    private val listener: ControlOverlayListener,
    @StringRes private val stopLabel: Int = R.string.android_control_stop_label
) : ControlDisplay {
    /** Tell it when a gesture or click of Apollo starts and ends, or it counts as the user's. */
    val ownGesture = OwnGesture(SystemClock::uptimeMillis)
    private val touches = TouchWatch(context, windows, ::touched)
    private val window = OverlayWindow(context, windows, ::rebuild)
    private val slide = BarSlide(window)
    private var status: ControlStatus? = null
    private var pill: ControlPill? = null
    private var fingertips = emptyList<ScreenPoint>()

    /** It keeps off this place if it can. */
    var spared: ScreenArea? = null
        set(value) {
            field = value
            place()
        }
    private val density get() = context.resources.displayMetrics.density
    private val area get() = windows.safeArea().toScreenArea()
    private val width get() = area.width.coerceAtMost((MAX_OVERLAY_WIDTH_DP * density).roundToInt())

    /** Where the overlay is on the display, or null while nothing is shown. */
    private val bounds get() = window.box?.toRect()

    /** Where nothing of Apollo or Android lies over apps. */
    val clearArea get() = area.besides(window.box)

    /** Where any of it can be seen, also while it slides. */
    val reach get() = window.reach?.toRect()

    override fun showStep(text: String) = show(ControlStatus.Step(plainLabel(text)))

    override fun showPaused() = show(ControlStatus.Paused)

    private fun show(shown: ControlStatus) {
        // The theme or font size may have changed since it was needed last.
        if (window.box == null) pill = null
        status = shown
        render()
        slide.shown()
    }

    override fun hide() {
        status = null
        forgetTarget()
        slide.leave()
    }

    override fun watchTouches(on: Boolean) = touches.watch(on)

    /** Keeps clear from now on, and waits until gestures at the [fingertips] pass the overlay. */
    override suspend fun clear(fingertips: List<ScreenPoint>, mark: Mark?): Boolean {
        this.fingertips = fingertips
        spared = (mark as? Mark.Outline)?.area
        if (fingertips.isEmpty() || window.box == null) return true
        val hasMoved = withTimeoutOrNull(ControlTiming.OVERLAY_MOVES_MS) {
            suspendCancellableCoroutine { waiting ->
                window.whenSettled { waiting.resume(true) }
            }
        }
        return hasMoved == true && fingertips.none { bounds?.contains(it.x, it.y) == true }
    }

    private fun rebuild() {
        if (status == null) return
        pill = null
        forgetTarget()
        render()
    }

    private fun forgetTarget() {
        fingertips = emptyList()
        spared = null
    }

    private fun render() {
        val shown = status ?: return
        val themed = ContextThemeWrapper(context, R.style.NormalTheme)
        val pill = pill ?: ControlPill(themed, listener, stopLabel).also { pill = it }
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
            wanted = ScreenArea(left, top, left + width, top + content.measuredHeight),
            area = area,
            avoided = bubbles().map { it.toScreenArea() } + fingertips.map { it.touched },
            spared = listOfNotNull(spared)
        )
        val display = windows.maximumWindowMetrics.bounds
        val edge = maxOf(area.top - display.top, display.bottom - area.bottom)
        window.show(content, box, edge)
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

private val ScreenPoint.touched
    get() = ScreenArea(x - FINGER, y - FINGER, x + FINGER, y + FINGER)
