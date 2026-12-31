package io.jeph.apollo.control

import android.content.Context
import android.view.ContextThemeWrapper
import android.view.View.MeasureSpec
import android.view.ViewConfiguration
import android.view.WindowManager
import androidx.annotation.StringRes
import io.jeph.apollo.R
import io.jeph.apollo.overlay.safeArea
import kotlin.math.roundToInt

internal const val MAX_OVERLAY_WIDTH_DP = 384

internal interface BarPlacement {
    /** Where the bar goes in the [area] if it would like to be at the [wanted] place. */
    fun place(wanted: ScreenArea, area: ScreenArea): ScreenArea

    /** The screen turned, or its look changed. */
    fun screenChanged()
}

/** Says over other apps that they are controlled, and lets the user stop that. */
internal class ControlBar(
    private val context: Context,
    private val windows: WindowManager,
    private val listener: ControlBarListener,
    @StringRes private val stopLabel: Int,
    private val placement: BarPlacement,
    /** Gets where the user drags the bar. Without it, the user can't. */
    onDragged: ((bar: ScreenArea, area: ScreenArea) -> Unit)? = null
) {
    private val drag = onDragged?.let { tell ->
        BarDrag(ViewConfiguration.get(context).scaledTouchSlop, ::box) { bar ->
            tell(bar, area)
            place()
        }
    }
    private val window = OverlayWindow(context, windows, drag, ::rebuild)
    private val slide = BarSlide(window)
    private var status: ControlStatus? = null
    private var pill: ControlPill? = null
    private val area get() = windows.safeArea().toScreenArea()
    private val width: Int
        get() {
            val widest = MAX_OVERLAY_WIDTH_DP * context.resources.displayMetrics.density
            return area.width.coerceAtMost(widest.roundToInt())
        }

    /** Where it is on the display, or null while it isn't shown. */
    val box: ScreenArea? get() = window.box

    /** Where any of it can be seen, also while it slides. */
    val reach get() = window.reach

    /** Where nothing of Apollo or Android lies over apps. */
    val clearArea get() = area.besides(box)
    val isHeld get() = drag?.isHeld == true
    val letsTouchesPass get() = window.letsTouchesPass

    fun show(shown: ControlStatus) {
        // The theme or font size may have changed since it was needed last.
        if (box == null) pill = null
        status = shown
        render()
        slide.shown()
    }

    fun hide() {
        status = null
        slide.leave()
    }

    /** Asks the [placement] again. */
    fun place() {
        val content = pill?.view?.takeIf { status != null } ?: return
        val area = area
        content.measure(
            MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(area.height, MeasureSpec.AT_MOST)
        )
        val left = area.left + (area.width - width) / 2
        val top = box?.top?.takeIf { window.shows(content) } ?: area.top
        val wanted = ScreenArea(left, top, left + width, top + content.measuredHeight)
        val display = windows.maximumWindowMetrics.bounds
        val edge = maxOf(area.top - display.top, display.bottom - area.bottom)
        window.show(content, placement.place(wanted, area), edge)
    }

    /** Calls [action] once the screen shows it in its place, unless it is hidden first. */
    fun whenSettled(action: () -> Unit) = window.whenSettled(action)

    /** Whatever is behind it gets the [touch]. */
    suspend fun <T> lettingPass(touch: suspend () -> T): T = window.lettingPass(touch)

    private fun rebuild() {
        if (status == null) return
        pill = null
        placement.screenChanged()
        render()
    }

    private fun render() {
        val shown = status ?: return
        val themed = ContextThemeWrapper(context, R.style.NormalTheme)
        val pill = pill ?: ControlPill(themed, listener, stopLabel).also { pill = it }
        pill.show(shown, width)
        place()
    }
}
