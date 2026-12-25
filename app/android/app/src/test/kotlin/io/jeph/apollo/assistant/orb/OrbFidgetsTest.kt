package io.jeph.apollo.assistant.orb

import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val STEP = 0.02f

class OrbFidgetsTest {
    private val fidgets = OrbFidgets(Random(7))

    @Test
    fun shouldSometimesSloshBothWaysAndSometimesSwirlOneWay() {
        val sloshes = List(60) {
            waitForMove()
            val sways = finishMove().map { it.sway }
            sways.min() < -0.1f && sways.max() > 0.1f
        }

        assertEquals(setOf(true, false), sloshes.toSet())
    }

    @Test
    fun shouldPauseForFiveToTwelveSecondsBetweenMoves() {
        val pauses = List(60) { waitForMove().also { finishMove() } }

        assertTrue(pauses.min() in 5f..6f)
        assertTrue(pauses.max() in 11f..12.1f)
    }

    @Test
    fun shouldStartAndEndEveryMoveAlmostStill() {
        repeat(60) {
            waitForMove()
            val shapes = finishMove()

            for (shape in listOf(shapes.first(), shapes.last())) {
                assertEquals(0f, shape.sway, 0.02f)
                assertEquals(0f, shape.surge, 0.02f)
            }
        }
    }

    @Test
    fun shouldPauseAgainAfterItIsStoppedInTheMiddleOfAMove() {
        waitForMove()
        repeat(20) { fidgets.advance(STEP) }

        fidgets.stop()

        assertFalse(fidgets.moving)
        assertEquals(0f, fidgets.surge, 0f)
        assertTrue(waitForMove() >= 5f)
    }

    private fun waitForMove(): Float {
        var steps = 0
        while (!fidgets.moving) {
            fidgets.advance(STEP)
            steps++
        }
        return steps * STEP
    }

    private fun finishMove() = buildList {
        while (fidgets.moving) {
            add(Shape(fidgets.sway, fidgets.surge))
            fidgets.advance(STEP)
        }
    }

    private data class Shape(val sway: Float, val surge: Float)
}
