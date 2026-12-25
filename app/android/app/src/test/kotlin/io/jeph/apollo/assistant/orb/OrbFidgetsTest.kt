package io.jeph.apollo.assistant.orb

import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val STEP = 0.02f

class OrbFidgetsTest {
    private val fidgets = OrbFidgets(Random(7))

    @Test
    fun shouldMakeEveryMoveButNeverTheSameTwiceInARow() {
        val peaks = List(60) {
            waitForMove()
            finishMove().maxOf { it.surge }
        }

        assertEquals(3, peaks.map { it.toInt() }.toSet().size)
        assertTrue(peaks.zipWithNext { a, b -> abs(a - b) }.min() > 0.5f)
    }

    @Test
    fun shouldTakeTurnsBetweenTheOtherMovesWhereItCannotStretch() {
        val moves = List(20) {
            waitForMove(stretches = false)
            finishMove()
        }

        assertEquals(0f, moves.flatten().maxOf { abs(it.tall) }, 0f)
        assertTrue(moves.all { move -> move.maxOf { abs(it.sway) } > 0.3f })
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
                assertEquals(0f, shape.tall, 0.02f)
                assertEquals(0f, shape.surge, 0.02f)
            }
        }
    }

    @Test
    fun shouldPauseAgainAfterItIsStoppedInTheMiddleOfAMove() {
        waitForMove()
        repeat(20) { fidgets.advance(STEP, stretches = true) }

        fidgets.stop()

        assertFalse(fidgets.moving)
        assertEquals(0f, fidgets.surge, 0f)
        assertTrue(waitForMove() >= 5f)
    }

    private fun waitForMove(stretches: Boolean = true): Float {
        var steps = 0
        while (!fidgets.moving) {
            fidgets.advance(STEP, stretches)
            steps++
        }
        return steps * STEP
    }

    private fun finishMove() = buildList {
        while (fidgets.moving) {
            add(Shape(fidgets.sway, fidgets.tall, fidgets.surge))
            fidgets.advance(STEP, stretches = true)
        }
    }

    private data class Shape(val sway: Float, val tall: Float, val surge: Float)
}
