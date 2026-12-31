package io.jeph.apollo.pilot

import android.content.Context
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import io.jeph.apollo.R
import io.jeph.apollo.overlay.boundsOnScreen
import io.jeph.apollo.overlay.coverCutout
import io.jeph.apollo.overlay.tryToAdd

private const val ISLAND_DP = 34
private const val CARD_MARGIN_DP = 16

/** Pilot's own windows over other apps. */
internal class PilotWindows(private val context: Context, private val windows: WindowManager) {
    private val density = context.resources.displayMetrics.density
    private val controls = mutableListOf<View>()
    private var ink: View? = null
    private val bars
        get() = windows.currentWindowMetrics.windowInsets
            .getInsetsIgnoringVisibility(WindowInsets.Type.systemBars())
    val islandHeight get() = maxOf(bars.top, (ISLAND_DP * density).toInt())

    fun showInk(view: View) {
        val place = layout(LayoutParams.MATCH_PARENT, Gravity.TOP)
        place.flags = place.flags or LayoutParams.FLAG_NOT_TOUCHABLE
        if (windows.tryToAdd(view, place)) ink = view
    }

    /** Returns false if Android refuses. */
    fun showIsland(view: View): Boolean {
        val place = layout(LayoutParams.WRAP_CONTENT, Gravity.TOP)
        place.flags = place.flags or LayoutParams.FLAG_KEEP_SCREEN_ON
        return showControl(view, place)
    }

    fun showCard(view: View, edge: Int): Boolean {
        val margin = (CARD_MARGIN_DP * density).toInt()
        val place = layout(LayoutParams.WRAP_CONTENT, edge)
        place.width = windows.currentWindowMetrics.bounds.width() - 2 * margin
        place.y = margin + if (edge == Gravity.TOP) bars.top else bars.bottom
        return showControl(view, place)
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
    fun covers(x: Int, y: Int) = controls.any { it.boundsOnScreen.contains(x, y) }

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
