package io.jeph.apollo.pilot

import io.jeph.apollo.control.ScreenArea
import kotlin.math.roundToInt

private const val MIDDLE = 0.5f

/** Where a bar is, as shares of the room around it, so that it can go along when the screen turns. */
internal data class BarSpot(val across: Float, val down: Float) {
    fun place(bar: ScreenArea, area: ScreenArea): ScreenArea {
        val left = area.left + ((area.width - bar.width) * across).roundToInt()
        val top = area.top + ((area.height - bar.height) * down).roundToInt()
        return ScreenArea(left, top, left + bar.width, top + bar.height)
    }

    companion object {
        /** The nearest spot in the [area] if the [bar] sticks out of it. */
        fun of(bar: ScreenArea, area: ScreenArea) = BarSpot(
            across = share(bar.left - area.left, area.width - bar.width),
            down = share(bar.top - area.top, area.height - bar.height)
        )
    }
}

private fun share(part: Int, room: Int) =
    if (room <= 0) MIDDLE else (part.toFloat() / room).coerceIn(0f, 1f)
