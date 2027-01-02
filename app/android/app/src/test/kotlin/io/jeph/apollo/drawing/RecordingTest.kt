package io.jeph.apollo.drawing

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Dart's `recorded_drawing_test.dart` plays what this records and looks at the pixels. */
class RecordingTest {
    @Test
    fun `should record the drawing that Flutter's test plays`() {
        val recorded = listOf(
            "steps ${Step.entries.joinToString(" ")}",
            "parts ${PathPart.entries.joinToString(" ")}"
        ) + Recording().run {
            val drawing = studio.drawing()
            listOf(record(drawing), record(drawing))
        }
        val file = File("../../test/shared/drawing/recorded_drawing.txt")
        val text = recorded.joinToString("\n", postfix = "\n")
        if (System.getenv("UPDATE_RECORDED_DRAWING") != null) file.writeText(text)

        assertEquals("Run it with UPDATE_RECORDED_DRAWING=1.", text, file.readText())
    }

    @Test
    fun `should hand over all values of a shader, each group of them in its place`() {
        val recording = Recording()
        recording.studio.program("other")
        val program = recording.studio.program("hat").apply {
            set(Value.TURN, floatArrayOf(1f, 2f, 3f, 4f, 5f, 6f))
            set(Value.SIZE, 7f, 8f)
        }

        recording.pen.shade(program, left = -1f, top = -2f, right = 3f, bottom = 4f)

        val values = listOf(7f, 8f, 0f, 0f, 1f, 2f, 3f, 0f, 4f, 5f, 6f)
        assertEquals(
            listOf(Step.SHADE.ordinal.toFloat(), -1f, -2f, 3f, 4f, 1f, 11f) + values,
            recording.steps.take(recording.size)
        )
        assertEquals(listOf("other", "hat"), recording.programs)
    }

    @Test
    fun `should forget only a picture that nobody shows any more`() {
        val recording = Recording()
        val (old, new) = List(2) {
            recording.studio.picture(recording.studio.program("hat"), Blend.OVER)
        }
        listOf(old, new).forEach { recording.pen.redraw(it, width = 4, height = 4) }
        recording.pen.picture(old)
        val forgotten = mutableListOf<Float>()
        repeat(1_000) {
            recording.startAgain()
            forgotten += recording.steps.take(recording.size)
            recording.pen.picture(new)
        }

        assertTrue(old.isLost)
        assertFalse(new.isLost)
        assertEquals(listOf(Step.FORGET.ordinal.toFloat(), 0f), forgotten)
    }

    private enum class Value(
        override val offset: Int,
        override val size: Int,
        override val count: Int
    ) : Uniform {
        SIZE(offset = 0, size = 2, count = 1),
        TURN(offset = 4, size = 3, count = 2);

        override val key = name
    }

    private fun Recording.record(draw: InkPen.() -> Unit): String {
        inkPen.draw()
        return steps.take(size).joinToString(" ", prefix = "frame ").also { startAgain() }
    }

    /** One thing in each of the squares of 10 pixels, from left to right. */
    private fun Studio.drawing(): InkPen.() -> Unit {
        val square = path {
            moveTo(-3f, -3f)
            lineTo(3f, -3f)
            lineTo(3f, 3f)
            lineTo(-3f, 3f)
            close()
        }
        val leaf = path {
            moveTo(-4f, 0f)
            quadTo(0f, -8f, 4f, 0f)
            conicTo(0f, 2f, -4f, 0f, weight = 0.5f)
            close()
        }
        val cross = icon(side = 24f, lineWidth = 6f) {
            moveTo(3f, 3f)
            lineTo(21f, 21f)
        }
        val slash = path {
            moveTo(-3f, 3f)
            lineTo(3f, -3f)
        }
        val sideways = linear(-5f, 0f, 5f, 0f, from = RED, to = BLUE)
        val glow = radial(5f, from = GREEN, to = 0)
        val things = listOf<InkPen.() -> Unit>(
            { rectangle(-5f, -5f, 5f, 5f, RED) },
            { rectangle(-5f, -5f, 5f, 5f, sideways) },
            { circle(5f, BLUE) },
            { circle(5f, glow) },
            { shape(square, GREEN) },
            { shape(square, RED, spread = 2f) },
            { shape(leaf, sideways) },
            { icon(cross, side = 10, BLUE) },
            {
                rotate(degrees = 90f)
                scale(1f, 0.5f)
                rectangle(0f, -5f, 5f, 5f, GREEN)
            },
            { roundedRectangle(-5f, -5f, 5f, 5f, corner = 5f, RED) },
            { line(slash, width = 4f, BLUE) }
        )
        return {
            things.forEachIndexed { index, draw ->
                saved {
                    translate(10f * index + 5, 5f)
                    draw()
                }
            }
        }
    }
}

private const val RED = 0xFFFF0000.toInt()
private const val GREEN = 0xFF00FF00.toInt()
private const val BLUE = 0xFF0000FF.toInt()
