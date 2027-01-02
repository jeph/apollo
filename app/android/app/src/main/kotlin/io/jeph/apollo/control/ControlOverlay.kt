package io.jeph.apollo.control

import android.content.Context
import android.graphics.Rect
import android.view.WindowManager
import io.jeph.apollo.R
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

private const val FINGER = 24

internal interface ControlOverlayListener : ControlBarListener {
    fun onUserTouched()
}

/** What floats over other apps while Hermes controls the device. Main thread only. */
internal class ControlOverlay(
    context: Context,
    windows: WindowManager,
    private val bubbles: () -> List<Rect>,
    isSheetOpen: () -> Boolean,
    listener: ControlOverlayListener
) : ControlDisplay {
    private var fingertips = emptyList<ScreenPoint>()

    /** The bar keeps off this place if it can. */
    private var spared: ScreenArea? = null
    private val bar = ControlBar(
        context,
        windows,
        listener,
        context.getString(R.string.android_control_stop_label),
        object : BarPlacement {
            override fun place(wanted: ScreenArea, area: ScreenArea) = placeOverlay(
                wanted,
                area,
                avoided = bubbles().map { it.toScreenArea() } + fingertips.map { it.touched },
                spared = listOfNotNull(spared)
            )

            override fun screenChanged() = forgetTarget()
        }
    )
    private val touches = UserTouches(
        context,
        windows,
        apollo = { bubbles().map { it.toScreenArea() } + listOfNotNull(bar.box) },
        isSheetOpen,
        listener::onUserTouched
    )
    val ownGesture get() = touches.ownGesture

    /** Where nothing of Apollo or Android lies over apps. */
    val clearArea get() = bar.clearArea

    /** Where any of the bar can be seen, also while it slides. */
    val reach get() = bar.reach?.toRect()

    override fun showStep(text: String) = bar.show(ControlStatus.Step(plainLabel(text)))

    override fun showPaused() = bar.show(ControlStatus.Paused)

    override fun hide() {
        forgetTarget()
        bar.hide()
    }

    override fun watchTouches(on: Boolean) = touches.watch(on)

    /** Keeps clear from now on, and waits until gestures at the [fingertips] pass the overlay. */
    override suspend fun clear(fingertips: List<ScreenPoint>, mark: Mark?): Boolean {
        this.fingertips = fingertips
        spared = (mark as? Mark.Outline)?.area
        bar.place()
        if (fingertips.isEmpty() || bar.box == null) return true
        val hasMoved = withTimeoutOrNull(ControlTiming.OVERLAY_MOVES_MS) {
            suspendCancellableCoroutine { waiting ->
                bar.whenSettled { waiting.resume(true) }
            }
        }
        return hasMoved == true && fingertips.none { bar.box?.contains(it.x, it.y) == true }
    }

    private fun forgetTarget() {
        fingertips = emptyList()
        spared = null
    }
}

private val ScreenPoint.touched
    get() = ScreenArea(x - FINGER, y - FINGER, x + FINGER, y + FINGER)
