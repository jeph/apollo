package io.jeph.apollo.overlay

import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GlideTest {
    private val leftDock = 27f
    private val rightDock = 385f
    private val heights = 42f..800f

    private class Moment(val time: Float, val x: Float, val y: Float, val speed: Float)

    private fun Flight.moments(frame: Float = 1 / 120f): List<Moment> {
        val moments = mutableListOf(Moment(0f, x.position, y.position, speed))
        while (!hasLanded && moments.last().time < 5f) {
            advance(frame)
            moments += Moment(moments.last().time + frame, x.position, y.position, speed)
        }
        return moments
    }

    private fun Release.toRight(y: Float = stopY) =
        toEdge(rightDock, y.coerceIn(heights), right = true, heights)

    private fun arrival(speed: Float) = Release(leftDock, 400f, speed, 0f).toRight().moments()
        .first { it.x > rightDock - 5f }.time

    @Test
    fun shouldFlyAsHighAsItIsFlicked() {
        val gentle = Release(rightDock, 700f, 0f, -450f).toRight().moments().last().y
        val hard = Release(rightDock, 700f, 0f, -2250f).toRight().moments().last().y

        assertEquals(600f, gentle, 1f)
        assertEquals(200f, hard, 1f)
    }

    @Test
    fun shouldCrossTheScreenFasterWhenItIsFlickedHarder() {
        val gentle = arrival(speed = 700f)
        val firm = arrival(speed = 1500f)
        val hard = arrival(speed = 3000f)

        assertTrue("$gentle, $firm, $hard", gentle > 1.4f * firm && firm > 1.8f * hard)
    }

    @Test
    fun shouldDriftToTheEdgeWithoutBeingShotThere() {
        val moments = Release(205f, 400f, 0f, 0f).toRight().moments()

        assertTrue(moments.maxOf { it.speed } < 400f)
        assertTrue(moments.last().time in 0.6f..1.2f)
    }

    @Test
    fun shouldArriveGentlyAfterAFlickAcrossTheScreen() {
        val moments = Release(leftDock, 400f, 800f, 0f).toRight().moments()

        assertTrue(moments.first { it.x >= rightDock - 1f }.speed < 250f)
        assertTrue(moments.maxOf { it.x } < rightDock + 8f)
    }

    @Test
    fun shouldBounceBackOnlyALittleFromTheHardestThrow() {
        val moments = Release(leftDock, 400f, 9_000f, -9_000f).toRight().moments()
        val landing = moments.dropWhile { it.x < rightDock }

        assertTrue(moments.maxOf { it.x } < rightDock + BUBBLE_RADIUS)
        assertTrue(moments.minOf { it.y } > heights.start - BUBBLE_RADIUS)
        assertTrue(landing.minOf { it.x } > rightDock - 24f)
        assertTrue(moments.last().time < 1.6f)
    }

    @Test
    fun shouldLandRightWhereItIsDocked() {
        val last = Release(120f, 300f, 900f, -700f).toRight(y = 250f).moments().last()

        assertEquals(rightDock, last.x, 0.5f)
        assertEquals(250f, last.y, 0.5f)
    }

    @Test
    fun shouldFlyTheSameWayAtEveryFrameRate() {
        val release = Release(leftDock, 600f, 1200f, -900f)

        val slow = release.toRight().moments(frame = 1 / 30f).first { it.time >= 0.2f }
        val fast =
            release.toRight().moments(frame = 1 / 120f).first { it.time >= slow.time - 0.001f }

        assertEquals(slow.x, fast.x, 2f)
        assertEquals(slow.y, fast.y, 2f)
    }

    @Test
    fun shouldReturnToItsPlaceInTheRowQuickly() {
        val moments = Release(100f, 500f, 300f, 200f).backTo(300f, 90f).moments()

        assertEquals(300f, moments.last().x, 0.5f)
        assertTrue(moments.last().time < 0.9f)
        assertTrue(moments.zipWithNext().all { (a, b) -> abs(b.y - a.y) < 30f })
    }

    @Test
    fun shouldStayOnItsSideAfterAFaintFlick() {
        assertTrue(Release(360f, 400f, -400f, 0f).goesRight(width = 412f, draggedX = -25f))
    }

    @Test
    fun shouldCrossThePhoneWithAnEasyFlick() {
        assertFalse(Release(340f, 400f, -750f, 0f).goesRight(width = 412f, draggedX = -45f))
        assertTrue(Release(72f, 400f, 750f, 0f).goesRight(width = 412f, draggedX = 45f))
    }

    @Test
    fun shouldCrossATabletWithAnEasyFlick() {
        assertFalse(Release(794f, 400f, -830f, 150f).goesRight(width = 900f, draggedX = -68f))
    }

    @Test
    fun shouldUseTheNearestEdgeForASlowDrag() {
        assertFalse(Release(300f, 400f, 210f, 0f).goesRight(width = 900f, draggedX = 262f))
    }

    @Test
    fun shouldKeepItsSideWhenItIsThrownMostlyUp() {
        assertTrue(Release(340f, 600f, -900f, -2600f).goesRight(width = 412f, draggedX = -45f))
    }

    @Test
    fun shouldIgnoreABriefTwitchAtRelease() {
        assertFalse(Release(49f, 400f, 720f, 0f).goesRight(width = 400f, draggedX = 11f))
    }
}
