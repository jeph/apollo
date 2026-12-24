package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.BUBBLE_RADIUS
import io.jeph.apollo.overlay.DOCK_INSET
import io.jeph.apollo.overlay.dockX
import kotlin.math.abs
import kotlin.math.hypot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val FRAME_SECONDS = 0.033f
private const val EASE = 0.2f

class OrbDropletTest {
    private val droplet = OrbDroplet()

    @Test
    fun shouldStayInsideTheWindowOfADockedBubbleOnItsWayRound() {
        val toEdge = dockX(width = 400, density = 1f, rightEdge = false)
        droplet.working = true

        repeat(300) {
            droplet.step()

            val radius = droplet.radius * BUBBLE_DIAMETER
            assertTrue(abs(droplet.x) * BUBBLE_DIAMETER + radius < toEdge)
            assertTrue(abs(droplet.y) * BUBBLE_DIAMETER + radius < DOCK_INSET)
        }
    }

    @Test
    fun shouldPassBothInFrontOfAndBehindTheBubble() {
        droplet.working = true

        val depths = List(100) {
            droplet.step()
            droplet.depth
        }

        assertTrue(depths.max() > 0.9f)
        assertTrue(depths.min() < -0.9f)
    }

    @Test
    fun shouldFallInFromOutsideTheBubbleWhereverHermesFinishes() {
        for (circledFrames in 20..100 step 5) {
            val droplet = OrbDroplet()
            droplet.working = true
            repeat(circledFrames) { droplet.step() }

            droplet.finish()
            val framesUntilFall = generateSequence { droplet.step() }.take(100)
                .takeWhile { !droplet.falling }.count()

            assertTrue(framesUntilFall * FRAME_SECONDS < 1.3f)
            assertTrue(hypot(droplet.x, droplet.y) * BUBBLE_DIAMETER > BUBBLE_RADIUS)
        }
    }

    @Test
    fun shouldBeGoneAndStillOnceItHasFallenIn() {
        droplet.working = true
        repeat(30) { droplet.step() }
        droplet.finish()

        repeat(100) { droplet.step() }

        assertEquals(0f, droplet.presence, 0f)
        assertFalse(droplet.moving)
    }

    @Test
    fun shouldCircleAgainWhenNewWorkArrivesDuringTheFall() {
        droplet.working = true
        repeat(30) { droplet.step() }
        droplet.finish()
        while (!droplet.falling) droplet.step()

        droplet.working = true
        repeat(100) { droplet.step() }

        assertEquals(1f, droplet.presence, 0.01f)
        assertFalse(droplet.falling)
    }

    @Test
    fun shouldFadeAwayWithoutFallingWhenTheWorkEndsWithoutAResult() {
        droplet.working = true
        repeat(30) { droplet.step() }

        droplet.working = false
        repeat(60) {
            droplet.step()
            assertFalse(droplet.falling)
        }

        assertFalse(droplet.moving)
    }

    @Test
    fun shouldShowNothingForAResultWithoutEarlierWork() {
        droplet.land()

        repeat(100) { droplet.step() }

        assertEquals(0f, droplet.presence, 0f)
        assertFalse(droplet.moving)
    }

    @Test
    fun shouldWaitInPlainSightOutsideTheBubbleWithoutAnimation() {
        droplet.working = true

        droplet.jumpToEnd()

        assertEquals(1f, droplet.presence, 0f)
        assertTrue(hypot(droplet.x, droplet.y) * BUBBLE_DIAMETER > BUBBLE_RADIUS)
    }

    @Test
    fun shouldDisappearAtOnceWithoutAnimation() {
        droplet.working = true
        droplet.jumpToEnd()
        droplet.finish()

        droplet.jumpToEnd()

        assertEquals(0f, droplet.presence, 0f)
    }

    private fun OrbDroplet.finish() {
        land()
        working = false
    }

    private fun OrbDroplet.step() = advance(FRAME_SECONDS, EASE)
}
