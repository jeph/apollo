package io.jeph.apollo.pilot

import android.content.Context
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import io.jeph.apollo.R
import io.jeph.apollo.control.MAX_OVERLAY_WIDTH_DP
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.toScreenArea
import io.jeph.apollo.overlay.boundsOnScreen
import io.jeph.apollo.overlay.coverCutout
import io.jeph.apollo.overlay.safeArea
import io.jeph.apollo.overlay.tryToAdd

/** Pilot's own windows over other apps. */
internal class PilotWindows(private val context: Context, private val windows: WindowManager) {
    private val density = context.resources.displayMetrics.density
    private val controls = mutableListOf<View>()
    val controlBounds get() = controls.map { it.boundsOnScreen }
    private var ink: View? = null

    fun showInk(view: View) {
        val place = layout(LayoutParams.MATCH_PARENT, Gravity.TOP)
        place.flags = place.flags or
            LayoutParams.FLAG_NOT_TOUCHABLE or
            LayoutParams.FLAG_KEEP_SCREEN_ON
        if (windows.tryToAdd(view, place)) ink = view
    }

    /**
     * At the [edge] of the [free] area if it fits in there. Returns what the user can read of it,
     * which is nothing if Android refuses.
     */
    fun showCard(card: ConfirmCard, edge: Int, free: ScreenArea): QuestionView {
        val place = layout(LayoutParams.WRAP_CONTENT, edge)
        val display = windows.maximumWindowMetrics.bounds
        place.width = free.width.coerceAtMost((MAX_OVERLAY_WIDTH_DP * density).toInt())
        val whole = card.measure(place.width)
        val area = free.takeIf { whole <= it.height } ?: windows.safeArea().toScreenArea()
        val view = if (whole <= area.height) {
            QuestionView.WHOLE
        } else {
            card.shorten(place.width, area.height)
        }
        place.y = if (edge == Gravity.TOP) area.top - display.top else display.bottom - area.bottom
        return if (showControl(card.view, place)) view else QuestionView.NOTHING
    }

    fun remove(control: View) {
        if (controls.remove(control)) windows.removeViewImmediate(control)
    }

    fun close() {
        controls.toList().forEach(::remove)
        ink?.let(windows::removeViewImmediate)
        ink = null
    }

    /** Whether one of Pilot's own controls is there. */
    fun covers(x: Int, y: Int) = controlBounds.any { it.contains(x, y) }

    private fun showControl(view: View, place: LayoutParams): Boolean {
        val isShown = windows.tryToAdd(view, place)
        if (isShown) controls += view
        return isShown
    }

    private fun layout(size: Int, edge: Int) = LayoutParams(
        size,
        size,
        LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        LayoutParams.FLAG_NOT_FOCUSABLE or
            LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            LayoutParams.FLAG_LAYOUT_NO_LIMITS or
            LayoutParams.FLAG_HARDWARE_ACCELERATED,
        PixelFormat.TRANSLUCENT
    ).apply {
        gravity = edge or Gravity.CENTER_HORIZONTAL
        title = context.getString(R.string.pilot_window)
        setFitInsetsTypes(0)
        coverCutout()
    }
}
