package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LiveTapsTest {
    private val taps = LiveTaps(doubleTapMs = 300, longPressMs = { 400 })

    @Test
    fun shouldReportTheFirstTapAtOnceAndTheSecondAsADoubleTap() {
        assertEquals(BubbleGesture.TAP, taps.gesture(pressed = 1_000, released = 1_080))
        assertEquals(BubbleGesture.DOUBLE_TAP, taps.gesture(pressed = 1_380, released = 1_450))
    }

    @Test
    fun shouldTakeTwoSlowTapsAsSeparateOnes() {
        taps.gesture(pressed = 1_000, released = 1_080)

        assertEquals(BubbleGesture.TAP, taps.gesture(pressed = 1_381, released = 1_450))
    }

    @Test
    fun shouldStartOverAfterADoubleTap() {
        taps.gesture(pressed = 1_000, released = 1_080)
        taps.gesture(pressed = 1_200, released = 1_280)

        assertEquals(BubbleGesture.TAP, taps.gesture(pressed = 1_400, released = 1_480))
    }

    @Test
    fun shouldIgnoreALongPressAndForgetTheTapBeforeIt() {
        taps.gesture(pressed = 1_000, released = 1_080)

        assertNull(taps.gesture(pressed = 1_200, released = 1_600))
        assertEquals(BubbleGesture.TAP, taps.gesture(pressed = 1_700, released = 1_780))
    }
}
