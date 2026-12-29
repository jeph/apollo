package io.jeph.apollo.assistant.orb

import kotlin.math.hypot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val FRAME = 16L

class OrbLagTest {
    private val lag = OrbLag()

    @Test
    fun shouldTrailBehindTheFinger() {
        lag.drag(stepX = 0f, stepY = 30f)

        assertEquals(0f, lag.x, 0.001f)
        assertTrue(lag.y > 0.05f)
    }

    @Test
    fun shouldStayCloseInAnEndlesslyFastFling() {
        val farthest = (0 until 200).maxOf {
            val position = if (it / 10 % 2 == 0) 0f else 100_000f
            lag.advance(OrbPlace(position, position, 100f), FRAME)
            hypot(lag.x, lag.y)
        }

        assertTrue("trails by $farthest", farthest < 0.35f)
    }

    @Test
    fun shouldWobbleAfterItStopsAndThenComeFullyToRest() {
        lag.drag(stepX = 30f, stepY = 0f)
        val before = lag.x

        val trail = List(300) {
            lag.advance(OrbPlace(600f, 0f, 100f), FRAME)
            lag.x
        }

        assertTrue(before < 0f)
        assertTrue(trail.any { it > 0.02f })
        assertTrue(lag.still)
        assertEquals(0f, hypot(lag.x, lag.y), 0f)
    }

    @Test
    fun shouldNotReactWhenItShowsUpSomewhereElse() {
        lag.advance(OrbPlace(0f, 0f, 100f), FRAME)
        lag.advance(null, FRAME)

        lag.advance(OrbPlace(900f, 900f, 100f), FRAME)

        assertTrue(lag.still)
    }

    @Test
    fun shouldIgnoreASecondDrawInTheSameFrame() {
        lag.drag(stepX = 30f, stepY = 0f)
        val before = lag.x to lag.y

        lag.advance(OrbPlace(5_000f, 0f, 100f), 0)

        assertEquals(before, lag.x to lag.y)
        assertFalse(lag.still)
    }

    private fun OrbLag.drag(stepX: Float, stepY: Float) {
        for (step in 0..20) advance(OrbPlace(step * stepX, step * stepY, 100f), FRAME)
    }
}
