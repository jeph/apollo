package io.jeph.apollo.pilot

import io.jeph.apollo.control.ScreenArea
import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Test

private const val STRIDE = 8
private const val UNTOUCHED: Byte = 7

private fun picture() = VideoPicture(6, 4, plane(rows = 4), plane(rows = 2), plane(rows = 2))

private fun plane(rows: Int) =
    ColorPlane(ByteBuffer.wrap(ByteArray(rows * STRIDE) { UNTOUCHED }), STRIDE)

private val VideoPicture.lines
    get() = listOf(y, u, v).map { plane -> plane.bytes.array().toList().chunked(STRIDE) }

private fun row(vararg values: Int) = values.map(Int::toByte)

class StripTest {
    @Test
    fun shouldReplaceOnlyItsAreaOfThePicture() {
        val red = 0xFFFF0000.toInt()
        val white = 0xFFFFFFFF.toInt()
        val pixels = intArrayOf(red, red, white, white, red, red, white, white)
        val picture = picture()

        Strip(ScreenArea(2, 2, 6, 4), pixels).cover(picture)

        val (y, u, v) = picture.lines
        val untouched = row(7, 7, 7, 7, 7, 7, 7, 7)
        val changed = row(7, 7, 81, 81, 235, 235, 7, 7)
        assertEquals(listOf(untouched, untouched, changed, changed), y)
        assertEquals(listOf(untouched, row(7, 90, 128, 7, 7, 7, 7, 7)), u)
        assertEquals(listOf(untouched, row(7, 240, 128, 7, 7, 7, 7, 7)), v)
    }

    @Test
    fun shouldLeaveAPictureAloneThatIsTooSmall() {
        val picture = picture()

        Strip(ScreenArea(4, 0, 8, 2), IntArray(8)).cover(picture)

        assertEquals(picture().lines, picture.lines)
    }
}
