package io.jeph.apollo.assistant.orb.pip

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class CurveTest {
    @Test
    fun shouldRestAtTheFirstAndLastStopOfAPath() {
        val curve = path(Stop(at = 1f, value = 2f), Stop(at = 2f, value = 4f))

        val values = listOf(0f, 1f, 1.5f, 2f, 9f).map(curve::at)

        assertValues(listOf(2f, 2f, 3f, 4f, 4f), values)
    }

    @Test
    fun shouldHoldInTheMiddleAndBeGoneOutside() {
        val curve = hold(from = 1f, to = 3f, soft = 0.5f, size = 0.8f)

        val values = listOf(0f, 1f, 1.25f, 2f, 2.75f, 3f, 4f).map(curve::at)

        assertValues(listOf(0f, 0f, 0.4f, 0.8f, 0.4f, 0f, 0f), values)
    }

    @Test
    fun shouldShutTheEyesInTheMiddleOfABlink() {
        val curve = blinkAt(1f)

        val values = listOf(0.9f, 1f, 1f + BLINK / 2, 1f + BLINK, 2f).map(curve::at)

        assertValues(listOf(0f, 0f, 1f, 0f, 0f), values)
    }

    @Test
    fun shouldStartABounceFromRestUnlikeASpring() {
        val starts = listOf(
            spring(from = 1f, size = 0.3f, speed = 20f),
            bounce(from = 1f, size = 0.3f, speed = 20f)
        ).map { it.at(1f) }

        assertValues(listOf(0.3f, 0f), starts)
    }

    private fun assertValues(expected: List<Float>, actual: List<Float>) {
        assertEquals(expected.size, actual.size)
        val isClose = expected.zip(actual).all { (a, b) -> abs(a - b) < 0.02f }
        assertTrue(isClose, "expected $expected, got $actual")
    }
}
