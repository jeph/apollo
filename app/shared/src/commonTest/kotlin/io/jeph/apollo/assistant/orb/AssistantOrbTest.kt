package io.jeph.apollo.assistant.orb

import io.jeph.apollo.drawing.NotedPen
import io.jeph.apollo.drawing.NotedStudio
import io.jeph.apollo.overlay.FRAME_RATE
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class AssistantOrbTest {
    private val device = object : Device {
        override var isAnimated = true
        override var isSaving = false
    }
    private val orb = AssistantOrb(NotedStudio(), prepare = {})
    private var now = 1_000_000L

    @Test
    fun `it breathes at rest`() {
        assertNotNull(settle())
    }

    @Test
    fun `it stands still at rest while the device saves power but still shows a new mood`() {
        device.isSaving = true
        assertNull(settle())

        orb.mood = OrbMood.WORKING
        assertEquals(FRAME_RATE, settle(still = true))
    }

    @Test
    fun `it stands still where it is told to`() {
        assertNull(settle(still = true))
    }

    @Test
    fun `it shows a new mood at once without animations and asks for no other frame`() {
        device.isAnimated = false
        orb.mood = OrbMood.WORKING
        assertNull(draw())
    }

    @Test
    fun `only a sound wakes a silent call that stands still`() {
        orb.live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false, isMuted = true)
        settle(still = true)
        var wakes = 0

        orb.hear(user = 0f, voice = 0f) { wakes++ }
        assertEquals(0, wakes)
        orb.hear(user = 0f, voice = 0.5f) { wakes++ }
        assertEquals(1, wakes)
    }

    /** What it asks for after five seconds. */
    private fun settle(still: Boolean = false): Int? {
        repeat(5 * FRAME_RATE) { draw(still) }
        return draw(still)
    }

    private fun draw(still: Boolean = false): Int? {
        now += 1_000 / FRAME_RATE
        return orb.draw(NotedPen(), SEAT, now, device, still, spot = SEAT)
    }
}

private val SEAT = OrbPlace(centerX = 100f, centerY = 100f, diameter = 64f)
