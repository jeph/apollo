package io.jeph.apollo.overlay

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class BubbleMotionTest {
    @Test
    fun shouldRestWhereItsWindowCanStartOnAWholePixel() {
        val inset = 110.25f

        val center = dockY(height = 2219f, inset, position = 0.4321f)

        assertEquals(864f, center - inset, 0f)
    }

    @Test
    fun shouldReachOverTheRightEdge() {
        val center = dockX(1080f, 3f, true)
        assertTrue(center + BUBBLE_RADIUS * 3f > 1080)
    }

    @Test
    fun shouldReachOverTheLeftEdge() {
        val center = dockX(1080f, 3f, false)
        assertTrue(center - BUBBLE_RADIUS * 3f < 0)
    }

    @Test
    fun shouldKeepAFreePlaceBesideTheOtherBubble() {
        assertEquals(0.7f, clearPosition(0.7f, other = 0.47f, spacing = 0.1f), 0f)
    }

    @Test
    fun shouldDockOnTheNearerSideOfTheOtherBubble() {
        assertEquals(0.6f, clearPosition(0.52f, other = 0.5f, spacing = 0.1f), 0.001f)
        assertEquals(0.4f, clearPosition(0.48f, other = 0.5f, spacing = 0.1f), 0.001f)
    }

    @Test
    fun shouldStayOnTheScreenWhenTheOtherBubbleIsInACorner() {
        assertEquals(0.1f, clearPosition(0f, other = 0f, spacing = 0.1f), 0.001f)
        assertEquals(0.9f, clearPosition(1f, other = 1f, spacing = 0.1f), 0.001f)
        assertEquals(0.15f, clearPosition(0.02f, other = 0.05f, spacing = 0.1f), 0.001f)
    }

    @Test
    fun shouldTreatAReleaseInsideTheTouchSlopAsATap() {
        assertFalse(exceedsSlop(dx = 6f, dy = -5f, slop = 8))
    }

    @Test
    fun shouldTreatADiagonalMoveBeyondTheTouchSlopAsADrag() {
        assertTrue(exceedsSlop(dx = 6f, dy = -6f, slop = 8))
    }
}
