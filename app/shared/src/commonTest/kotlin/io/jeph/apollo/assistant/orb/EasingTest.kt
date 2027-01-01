package io.jeph.apollo.assistant.orb

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class EasingTest {
    @Test
    fun shouldGoJustAsFarAtAnyFrameRate() {
        val inOneFrame = easing(rate = 8f, seconds = 0.1f)
        val inTenFrames = (1..10).fold(0f) { way, _ ->
            way + (1 - way) * easing(rate = 8f, seconds = 0.01f)
        }

        assertEquals(inOneFrame, inTenFrames, 0.0001f)
    }

    @Test
    fun shouldFollowAVoiceQuickerUpThanDown() {
        val up = followVoice(shown = 0f, level = 1f, seconds = 0.016f)
        val down = 1 - followVoice(shown = 1f, level = 0f, seconds = 0.016f)

        assertTrue(up > down, "up $up, down $down")
    }

    @Test
    fun shouldFadeInSoftlyAndThenRest() {
        val fade = Fade { true }

        val shown = List(100) {
            fade.advance(ease = 0.2f)
            fade.shown
        }

        assertTrue(shown[0] < shown[1] - shown[0], "starts with ${shown.take(2)}")
        assertEquals(1f, shown.last())
        assertFalse(fade.moving)
    }
}
