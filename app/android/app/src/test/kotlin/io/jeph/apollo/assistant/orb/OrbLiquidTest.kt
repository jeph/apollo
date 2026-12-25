package io.jeph.apollo.assistant.orb

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val FRAME = 16L
private val ROUND = floatArrayOf(1f, 0f, 1f)

class OrbLiquidTest {
    private val liquid = OrbLiquid()

    @Test
    fun shouldGrowLongerAndThinnerAlongTheWayItIsDragged() {
        liquid.drag(stepX = 30f, stepY = 0f)

        val (alongX, _, alongY) = liquid.unstretch
        assertTrue(alongX < 0.95f)
        assertTrue(alongY > 1.05f)
    }

    @Test
    fun shouldReachUpAndKeepItsAreaWithoutBeingDragged() {
        liquid.tall = 0.14f

        val (xx, xy, yy) = liquid.unstretch
        assertEquals(1.15f, 1 / yy, 0.01f)
        assertEquals(1f, xx * yy - xy * xy, 0.001f)
        assertTrue(liquid.still)
    }

    @Test
    fun shouldTrailBehindTheFinger() {
        liquid.drag(stepX = 0f, stepY = 30f)

        assertEquals(0f, liquid.lagX, 0.001f)
        assertTrue(liquid.lagY > 0.05f)
    }

    @Test
    fun shouldKeepItsAreaInAnEndlesslyFastDiagonalFling() {
        liquid.drag(stepX = 100_000f, stepY = -100_000f)

        val (xx, xy, yy) = liquid.unstretch
        assertTrue(xy != 0f)
        assertEquals(1f, xx * yy - xy * xy, 0.001f)
    }

    @Test
    fun shouldNeverStretchBeyondAThirdOfItsSize() {
        val longest = (0 until 200).minOf {
            val position = if (it / 10 % 2 == 0) 0f else 100_000f
            liquid.advance(OrbPlace(position, 0f, 100f), FRAME)
            liquid.unstretch[0]
        }

        assertTrue(longest > 0.75f)
    }

    @Test
    fun shouldWobbleAfterItStopsAndThenComeFullyToRest() {
        liquid.drag(stepX = 30f, stepY = 0f)

        val widths = List(300) {
            liquid.advance(OrbPlace(600f, 0f, 100f), FRAME)
            liquid.unstretch[0]
        }

        assertTrue(widths.any { it > 1.02f })
        assertTrue(liquid.still)
        assertArrayEquals(ROUND, liquid.unstretch, 0f)
    }

    @Test
    fun shouldNotReactWhenItShowsUpSomewhereElse() {
        liquid.advance(OrbPlace(0f, 0f, 100f), FRAME)
        liquid.advance(null, FRAME)

        liquid.advance(OrbPlace(900f, 900f, 100f), FRAME)

        assertTrue(liquid.still)
    }

    @Test
    fun shouldIgnoreASecondDrawInTheSameFrame() {
        liquid.drag(stepX = 30f, stepY = 0f)
        val before = liquid.unstretch

        liquid.advance(OrbPlace(5_000f, 0f, 100f), 0)

        assertArrayEquals(before, liquid.unstretch, 0f)
        assertFalse(liquid.still)
    }

    private fun OrbLiquid.drag(stepX: Float, stepY: Float) {
        for (step in 0..20) advance(OrbPlace(step * stepX, step * stepY, 100f), FRAME)
    }
}
