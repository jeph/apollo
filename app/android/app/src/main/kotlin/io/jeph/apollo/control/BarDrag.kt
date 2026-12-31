package io.jeph.apollo.control

import android.view.MotionEvent
import io.jeph.apollo.overlay.exceedsSlop
import kotlin.math.roundToInt

/** Moves a bar along with the finger on it. */
internal class BarDrag(
    private val slop: Int,
    private val box: () -> ScreenArea?,
    private val moveTo: (ScreenArea) -> Unit
) {
    private class Grip(val x: Float, val y: Float, val box: ScreenArea)

    private var grip: Grip? = null

    /** Whether a finger is on the bar. */
    var isHeld = false
        private set

    /** Whether the finger moves the bar and doesn't press its buttons. */
    var isDragging = false
        private set

    fun follow(event: MotionEvent) {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> begin(event.rawX, event.rawY)

            MotionEvent.ACTION_MOVE -> move(event.rawX, event.rawY)

            MotionEvent.ACTION_UP -> {
                move(event.rawX, event.rawY)
                end()
            }

            MotionEvent.ACTION_CANCEL -> end()

            // Android may tell about another finger from now on.
            else -> grip = null
        }
    }

    fun begin(x: Float, y: Float) {
        isHeld = true
        isDragging = false
        grip = box()?.let { Grip(x, y, it) }
    }

    fun move(x: Float, y: Float) {
        val grip = grip ?: return
        val dx = x - grip.x
        val dy = y - grip.y
        if (exceedsSlop(dx, dy, slop)) isDragging = true
        if (isDragging) moveTo(grip.box.movedBy(dx.roundToInt(), dy.roundToInt()))
    }

    fun end() {
        isHeld = false
        grip = null
    }
}

private fun ScreenArea.movedBy(dx: Int, dy: Int) =
    ScreenArea(left + dx, top + dy, right + dx, bottom + dy)
