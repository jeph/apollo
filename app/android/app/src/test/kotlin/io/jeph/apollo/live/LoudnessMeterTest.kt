package io.jeph.apollo.live

import java.nio.FloatBuffer
import org.junit.Assert.assertEquals
import org.junit.Test

class LoudnessMeterTest {
    private val levels = mutableListOf<Float>()
    private val meter = LoudnessMeter(chunksPerLevel = 5, levels::add)

    private fun hear(vararg samples: Float) = meter.hear(FloatBuffer.wrap(samples))

    private fun hearSilence(chunks: Int) = repeat(chunks) { hear(0f, 0f) }

    @Test
    fun shouldReportTheLoudestSampleOfEvery5Chunks() {
        hearSilence(2)
        hear(100f, 16_383.5f, -200f)
        hearSilence(2)

        assertEquals(listOf(0.5f), levels)
    }

    @Test
    fun shouldWaitForAll5Chunks() {
        hear(16_383.5f)
        hearSilence(3)

        assertEquals(emptyList<Float>(), levels)
    }

    @Test
    fun shouldHearBothHalvesOfAWave() {
        hear(100f, -16_383.5f)
        hearSilence(4)

        assertEquals(listOf(0.5f), levels)
    }

    @Test
    fun shouldFallSilentAfterASound() {
        hear(16_383.5f)
        hearSilence(9)

        assertEquals(listOf(0.5f, 0f), levels)
    }

    @Test
    fun shouldReportLastingSilenceOnceUntilTheNextSound() {
        hearSilence(20)
        hear(16_383.5f)
        hearSilence(4)

        assertEquals(listOf(0f, 0.5f), levels)
    }

    @Test
    fun shouldTakeNoiseThatNobodyHearsForSilence() {
        repeat(20) { hear(30f, -30f) }
        hear(16_383.5f)
        repeat(9) { hear(30f, -30f) }

        assertEquals(listOf(0f, 0.5f, 0f), levels)
    }

    @Test
    fun shouldNotReportMoreThanFullLoudness() {
        hear(-40_000f)
        hearSilence(4)

        assertEquals(listOf(1f), levels)
    }
}
