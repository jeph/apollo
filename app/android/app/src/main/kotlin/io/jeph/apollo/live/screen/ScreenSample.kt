package io.jeph.apollo.live.screen

import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.PictureSize
import kotlin.math.abs

/** The brightness of a few points in each cell of the screen. Covered cells are unknown. */
internal class ScreenSample(val columns: Int, val rows: Int) {
    private val points = ByteArray(columns * rows * POINTS_PER_CELL)
    private val covered = BooleanArray(columns * rows)
    val cells get() = columns * rows

    fun fits(other: ScreenSample) = columns == other.columns && rows == other.rows

    fun isCovered(cell: Int) = covered[cell]

    fun hasChanged(cell: Int, since: ScreenSample): Boolean {
        if (covered[cell] || since.covered[cell]) return false
        val first = cell * POINTS_PER_CELL
        return (first until first + POINTS_PER_CELL).any { point ->
            abs(brightness(point) - since.brightness(point)) > ScreenRules.BRIGHTNESS_STEP
        }
    }

    private fun brightness(point: Int) = points[point].toInt() and BRIGHTEST

    companion object {
        private const val PER_SIDE = ScreenRules.POINTS_PER_SIDE
        private const val POINTS_PER_CELL = PER_SIDE * PER_SIDE
        private const val POINT_DISTANCE = ScreenRules.CELL_SIZE / PER_SIDE

        /** [covers] are areas of the picture that Apollo itself is in. */
        fun of(
            size: PictureSize,
            covers: List<PictureArea>,
            brightnessAt: (x: Int, y: Int) -> Int
        ): ScreenSample {
            val sample = ScreenSample(
                size.width / ScreenRules.CELL_SIZE,
                size.height / ScreenRules.CELL_SIZE
            )
            covers.forEach(sample::cover)
            for (cell in 0 until sample.cells) {
                if (!sample.covered[cell]) sample.read(cell, brightnessAt)
            }
            return sample
        }
    }

    private fun cover(area: PictureArea) {
        val size = ScreenRules.CELL_SIZE
        for (row in (area.top / size).coerceAtLeast(0)..((area.bottom - 1) / size)) {
            if (row >= rows) return
            val from = (area.left / size).coerceIn(0, columns)
            val to = ((area.right - 1) / size + 1).coerceIn(from, columns)
            covered.fill(true, row * columns + from, row * columns + to)
        }
    }

    private fun read(cell: Int, brightnessAt: (x: Int, y: Int) -> Int) {
        val left = cell % columns * ScreenRules.CELL_SIZE + POINT_DISTANCE / 2
        val top = cell / columns * ScreenRules.CELL_SIZE + POINT_DISTANCE / 2
        for (point in 0 until POINTS_PER_CELL) {
            points[cell * POINTS_PER_CELL + point] = brightnessAt(
                left + point % PER_SIDE * POINT_DISTANCE,
                top + point / PER_SIDE * POINT_DISTANCE
            ).toByte()
        }
    }
}

private const val BRIGHTEST = 0xff
private const val GREEN_SHIFT = 8
private const val BLUE_SHIFT = 16

// Green counts twice, as it does to the eye.
private const val CHANNELS = 4

/** From 0 to 255. [pixel] has red in its lowest byte. */
internal fun brightnessOf(pixel: Int): Int {
    val red = pixel and BRIGHTEST
    val green = pixel shr GREEN_SHIFT and BRIGHTEST
    val blue = pixel shr BLUE_SHIFT and BRIGHTEST
    return (red + green + green + blue) / CHANNELS
}
