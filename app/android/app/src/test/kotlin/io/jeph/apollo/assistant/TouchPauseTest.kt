package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Test

class TouchPauseTest {
    @Test
    fun shouldLetATouchThroughOnlyIfItStartedAfterThePause() {
        val pause = TouchPause(lengthMs = 1_000)

        pause.start(now = 5_000)

        assertEquals(false, pause.isOver(pressed = 4_990))
        assertEquals(false, pause.isOver(pressed = 5_999))
        assertEquals(true, pause.isOver(pressed = 6_000))
    }
}
