package io.jeph.apollo.pilot

import android.content.Context
import android.graphics.Rect
import android.view.WindowManager
import io.jeph.apollo.R
import io.jeph.apollo.control.BarPlacement
import io.jeph.apollo.control.ControlBar
import io.jeph.apollo.control.ControlBarListener
import io.jeph.apollo.control.ControlStatus
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.control.placeOverlay
import io.jeph.apollo.control.toScreenArea

/** Says that Pilot is on. It stays where the user drags it for the rest of the session. */
internal class PilotBar(
    private val context: Context,
    windows: WindowManager,
    bubbles: () -> List<Rect>,
    listener: ControlBarListener
) {
    private var spot: BarSpot? = null
    private val bar = ControlBar(
        context,
        windows,
        listener,
        R.string.pilot_stop_label,
        object : BarPlacement {
            override fun place(wanted: ScreenArea, area: ScreenArea) = spot?.place(wanted, area)
                ?: placeOverlay(wanted, area, bubbles().map { it.toScreenArea() })

            override fun screenChanged() = Unit
        },
        onDragged = { bar, area -> spot = BarSpot.of(bar, area) }
    )
    val clearArea get() = bar.clearArea

    /** Where it gets touches itself. */
    val touchable get() = bar.box.takeUnless { bar.letsTouchesPass }

    /** Returns false if Android refuses to show it. */
    fun show(): Boolean {
        bar.show(ControlStatus.Step(context.getString(R.string.pilot_on)))
        return bar.box != null
    }

    fun hide() = bar.hide()

    /** The app behind it gets the [touch] that begins at [at]. */
    suspend fun during(at: ScreenPoint, touch: suspend () -> Miss?): Miss? = when {
        bar.box?.contains(at.x, at.y) != true -> touch()
        bar.isHeld -> Miss.BLOCKED
        else -> bar.lettingPass(touch)
    }
}
