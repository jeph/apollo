package io.jeph.apollo.pilot

import io.jeph.apollo.assistant.fittedSize
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.ScreenPoint
import kotlin.math.ceil
import kotlin.math.floor

/**
 * The size of Skydive's picture, which stays the same for a whole session. Once the display is
 * turned, Android fits it into the middle of the picture.
 */
internal data class PictureFrame(val width: Int, val height: Int) {
    fun scale(display: ScreenArea): Float =
        minOf(width / display.width.toFloat(), height / display.height.toFloat())

    fun left(display: ScreenArea) = (width - display.width * scale(display)) / 2

    fun top(display: ScreenArea) = (height - display.height * scale(display)) / 2

    fun onDisplay(point: PicturePoint, display: ScreenArea): ScreenPoint {
        val scale = scale(display)
        val x = (point.x + HALF - left(display)) / scale
        val y = (point.y + HALF - top(display)) / scale
        return ScreenPoint(
            display.left + x.toInt().coerceIn(0, display.width - 1),
            display.top + y.toInt().coerceIn(0, display.height - 1)
        )
    }

    /** Where the picture shows the [area], with even edges for video. */
    fun around(area: ScreenArea, display: ScreenArea): ScreenArea {
        val scale = scale(display)

        fun x(edge: Int) = (edge - display.left) * scale + left(display)

        fun y(edge: Int) = (edge - display.top) * scale + top(display)
        return ScreenArea(
            floor(x(area.left) / 2).toInt() * 2,
            floor(y(area.top) / 2).toInt() * 2,
            ceil(x(area.right) / 2).toInt() * 2,
            ceil(y(area.bottom) / 2).toInt() * 2
        ).within(ScreenArea(0, 0, width, height))
    }

    companion object {
        private const val HALF = 0.5f

        /** Video needs even edges. */
        fun of(display: ScreenArea): PictureFrame {
            val fitted = fittedSize(display.width, display.height)
            return PictureFrame(fitted.width / 2 * 2, fitted.height / 2 * 2)
        }
    }
}
