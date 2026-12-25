package io.jeph.apollo.voice

import java.nio.ShortBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Test

private const val HALF: Short = 16_384

class VoiceLevelsTest {
    private val levels = VoiceLevels(bars = 4, durationUs = 4_000)

    @Test
    fun shouldMeasureEachPartOfTheRecordingByItself() {
        levels.add(0, samples(0, 0))
        levels.add(1_000, samples(HALF, (-HALF).toShort()))
        levels.add(1_999, samples(HALF, HALF))
        levels.add(2_000, samples(Short.MIN_VALUE, Short.MIN_VALUE))

        assertLevels(0.0, 0.5, 1.0, 0.0)
    }

    @Test
    fun shouldCountSoundOutsideTheStatedDurationToTheNearestPart() {
        levels.add(-20, samples(HALF))
        levels.add(4_100, samples(Short.MIN_VALUE))

        assertLevels(0.5, 0.0, 0.0, 1.0)
    }

    private fun samples(vararg values: Short) = ShortBuffer.wrap(values)

    private fun assertLevels(vararg expected: Double) =
        assertArrayEquals(expected, levels.toDoubleArray(), 0.0)
}
