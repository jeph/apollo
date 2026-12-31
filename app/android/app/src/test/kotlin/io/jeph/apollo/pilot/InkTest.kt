package io.jeph.apollo.pilot

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class InkTest {
    private val ink = Ink()

    private fun draw(
        tool: String,
        gesture: String?,
        vararg points: Pair<Int, Int>,
        color: String? = null,
        text: String? = null
    ) = ink.draw(
        InkCommand(
            tool,
            gesture,
            points.map { (x, y) -> InkStep(Step(x.toDouble()), Step(y.toDouble())) },
            color,
            null,
            text
        )
    )

    private fun stroke(vararg points: Pair<Int, Int>, color: String) = InkMark.Stroke(
        points.map { (x, y) -> InkPoint(x.toDouble(), y.toDouble()) },
        color,
        4.0,
        isMarker = false
    )

    @Test
    fun shouldJoinTheMovesOfOneStroke() {
        draw("pen", "down", 10 to 10, color = "blue")
        draw("pen", "move", 20 to 20)
        draw("pen", "lift", 30 to 10)
        draw("pen", "move", 90 to 90)

        assertEquals(listOf(stroke(10 to 10, 20 to 20, 30 to 10, color = "blue")), ink.marks)
    }

    @Test
    fun shouldKeepTheColorOfAPenUntilItChanges() {
        draw("pen", "stroke", 1 to 1, color = "green")
        draw("pen2", "stroke", 2 to 2)
        draw("pen", "stroke", 3 to 3)

        assertEquals(
            listOf(
                stroke(1 to 1, color = "green"),
                stroke(2 to 2, color = "red"),
                stroke(3 to 3, color = "green")
            ),
            ink.marks
        )
    }

    @Test
    fun shouldReplaceATextWrittenAtTheSamePlace() {
        draw("text1", null, 50 to 60, color = "black", text = "Looking…")
        draw("text1", null, 50 to 60, color = "black", text = "Found it")

        val expected = InkMark.Text(InkPoint(50.0, 60.0), "Found it", "black", 26.0, null)
        assertEquals(listOf(expected), ink.marks)
    }

    @Test
    fun shouldOnlyEraseWhatTheEraserTouches() {
        draw("pen", "stroke", 10 to 10, color = "red")
        draw("pen", "stroke", 300 to 300)
        draw("eraser", "stroke", 12 to 12)

        assertEquals(listOf(stroke(300 to 300, color = "red")), ink.marks)
    }

    @Test
    fun shouldEraseWhatLiesBetweenTwoPointsOfTheEraser() {
        draw("pen", "stroke", 200 to 100, color = "red")
        draw("eraser", "stroke", 0 to 100, 400 to 100)

        assertEquals(emptyList<InkMark>(), ink.marks)
    }

    @Test
    fun shouldRefuseToolsItDoesNotHave() {
        assertFalse(draw("selection", "copy", 1 to 1))
    }
}
