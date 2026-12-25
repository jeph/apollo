package io.jeph.apollo.live.screen

import io.jeph.apollo.assistant.PictureArea
import java.io.DataInputStream
import java.util.zip.GZIPInputStream

private const val COLUMNS = 90
private const val ROWS = 200
private const val POINT_DISTANCE = 8

/**
 * Frames of a real screen, recorded on an emulator with Android 16. The file has the time of each
 * one in milliseconds and the brightness of the points that a sample reads.
 */
internal class RecordedScreen(name: String) {
    class Frame(val time: Int, val brightness: ByteArray)

    private val frames = buildList {
        val file = RecordedScreen::class.java.getResourceAsStream("/screens/$name.gz")
        DataInputStream(GZIPInputStream(requireNotNull(file)).buffered()).use { input ->
            while (true) {
                input.mark(1)
                if (input.read() < 0) break
                input.reset()
                val time = input.readInt()
                add(Frame(time, ByteArray(COLUMNS * ROWS).also(input::readFully)))
            }
        }
    }
    val length get() = frames.last().time

    fun at(time: Long): DrawnScreen {
        val brightness = frames.last { it.time <= time }.brightness
        return DrawnScreen().with(WHOLE) { x, y ->
            brightness[y / POINT_DISTANCE * COLUMNS + x / POINT_DISTANCE].toInt() and 0xff
        }
    }

    private companion object {
        val WHOLE = PictureArea(0, 0, PORTRAIT.width, PORTRAIT.height)
    }
}
