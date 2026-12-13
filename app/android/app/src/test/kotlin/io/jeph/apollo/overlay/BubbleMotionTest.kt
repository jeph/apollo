package io.jeph.apollo.overlay

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BubbleMotionTest {
    @Test
    fun shouldCrossAWideDisplayWithAShortLeftFlick() {
        assertFalse(dockOnRight(794f, 900f, -68f, -830f, 150f))
    }

    @Test
    fun shouldCrossAWideDisplayWithAShortRightFlick() {
        assertTrue(dockOnRight(90f, 900f, 52f, 700f, -100f))
    }

    @Test
    fun shouldUseTheNearestEdgeForASlowDrag() {
        assertFalse(dockOnRight(300f, 900f, 262f, 210f, 0f))
    }

    @Test
    fun shouldKeepTheSideDuringAMostlyVerticalFlick() {
        assertTrue(dockOnRight(790f, 900f, -72f, -800f, -1600f))
    }

    @Test
    fun shouldIgnoreABriefTwitchAtRelease() {
        assertFalse(dockOnRight(49f, 400f, 11f, 720f, 0f))
    }
}
