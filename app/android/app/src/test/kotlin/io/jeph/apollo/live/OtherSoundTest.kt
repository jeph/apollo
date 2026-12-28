package io.jeph.apollo.live

import io.jeph.apollo.timing.FakeClock
import org.junit.Assert.assertEquals
import org.junit.Test

class OtherSoundTest {
    private val clock = FakeClock()
    private var ends = 0
    private val sound = OtherSound(clock::schedule) { ends++ }

    @Test
    fun shouldEndOnceNothingHasPlayedForThreeSeconds() {
        sound.changed(isPlaying = true)
        clock.advance(60_000)
        sound.changed(isPlaying = false)
        clock.advance(2_999)
        val beforeThreeSeconds = ends
        clock.advance(1)

        assertEquals(0, beforeThreeSeconds)
        assertEquals(1, ends)
    }

    @Test
    fun shouldNotEndWhileAVideoLoads() {
        sound.changed(isPlaying = false)
        clock.advance(2_000)
        sound.changed(isPlaying = true)
        clock.advance(10_000)

        assertEquals(0, ends)
    }

    @Test
    fun shouldNotWaitLongerWhenSomethingElseChangesInTheSilence() {
        sound.changed(isPlaying = false)
        clock.advance(2_000)
        sound.changed(isPlaying = false)
        clock.advance(1_000)

        assertEquals(1, ends)
    }

    @Test
    fun shouldNotEndOnceForgotten() {
        sound.changed(isPlaying = false)
        sound.forget()
        clock.advance(10_000)

        assertEquals(0, ends)
    }
}
