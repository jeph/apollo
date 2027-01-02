package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.drawing.PathPart
import io.jeph.apollo.drawing.Recording
import io.jeph.apollo.drawing.Step
import kotlin.test.Test
import kotlin.test.assertEquals

private const val RED = 0xffdc2626.toInt()
private const val YELLOW = 0x80facc15.toInt()

class InkPainterTest {
    private val recording = Recording()

    /** A picture half as large as the display, so that everything is twice as large. */
    private val painter = InkPainter(
        PictureFrame(width = 500, height = 400),
        density = 1f,
        recording.studio,
        recording.writer
    )

    private fun line(color: String, isMarker: Boolean, vararg places: Pair<Int, Int>) =
        InkMark.Stroke(
            places.map { (x, y) -> InkPoint(x.toDouble(), y.toDouble()) },
            color,
            width = 4.0,
            isMarker
        )

    private fun text(x: Int, y: Int, text: String) =
        InkMark.Text(InkPoint(x.toDouble(), y.toDouble()), text, null, size = 20.0, ground = null)

    /** The steps since the last time. */
    private fun steps(draw: () -> Unit): List<Float> {
        recording.startAgain()
        draw()
        return recording.steps.take(recording.size)
    }

    private fun drawn() = steps { painter.draw(recording.inkPen) }

    private fun floats(vararg numbers: Number) = numbers.map { it.toFloat() }

    private fun color(argb: Int) = arrayOf<Number>(argb ushr 16, argb and 0xffff)

    @Test
    fun shouldDrawALineWhereSkydiveSawItAndMarkersBelow() {
        painter.resize(1_000, 800)

        val made = steps {
            painter.marks = listOf(
                line("red", isMarker = false, 10 to 20, 30 to 40),
                line("yellow", isMarker = true, 50 to 60)
            )
        }

        val (move, lineTo) = PathPart.MOVE.ordinal to PathPart.LINE.ordinal
        assertEquals(
            floats(Step.MAKE_PATH.ordinal, 1, 6, move, 100, 120, lineTo, 100, 120) +
                floats(Step.MAKE_PATH.ordinal, 2, 6, move, 20, 40, lineTo, 60, 80),
            made
        )
        assertEquals(
            floats(Step.LINE.ordinal, 1, 8, 0, *color(YELLOW)) +
                floats(Step.LINE.ordinal, 2, 8, 0, *color(RED)),
            drawn()
        )
    }

    @Test
    fun shouldOnlyMakeWhatIsNewAndForgetWhatIsGone() {
        painter.resize(1_000, 800)
        val (first, second, third) = List(3) { line("red", isMarker = false, it to it) }
        painter.marks = listOf(first, second)

        val made = steps { painter.marks = listOf(second, third) }

        assertEquals(floats(Step.MAKE_PATH.ordinal, 3), made.take(2))
        assertEquals(floats(Step.FORGET.ordinal, 1), made.takeLast(2))
    }

    @Test
    fun shouldDrawMarksThatCameBeforeItsSize() {
        painter.marks = listOf(line("red", isMarker = false, 10 to 20))
        assertEquals(emptyList(), drawn())

        painter.resize(1_000, 800)

        assertEquals(Step.LINE.ordinal.toFloat(), drawn().first())
    }

    @Test
    fun shouldKeepTextAndItsPlatterOnTheDisplay() {
        painter.resize(1_000, 800)
        painter.marks = listOf(text(490, 395, "in the corner"))

        val words = recording.words.next!!
        recording.words.measured(width = 300f, height = 50f)
        val steps = drawn()

        assertEquals("in the corner", words.text)
        assertEquals(40f, words.fontSize)
        assertEquals((1_000 - 2 * 16) / 2f, words.room)
        assertEquals(
            floats(Step.ROUNDED_RECTANGLE.ordinal, 676, 726, 992, 792),
            steps.take(5)
        )
        assertEquals(
            floats(Step.SAVE.ordinal, Step.TRANSLATE.ordinal, 684, 734, Step.WORDS.ordinal),
            steps.drop(8).take(5)
        )
    }

    @Test
    fun shouldPointAbovePlatters() {
        painter.resize(1_000, 800)
        painter.marks = listOf(text(10, 10, "below"))
        recording.words.measured(width = 30f, height = 10f)
        val before = drawn()

        painter.pointer = PicturePoint(100, 50)

        val after = drawn()
        assertEquals(before, after.take(before.size))
        assertEquals(
            floats(Step.SAVE.ordinal, Step.TRANSLATE.ordinal, 200, 100, Step.PATH.ordinal),
            after.drop(before.size).take(5)
        )
    }
}
