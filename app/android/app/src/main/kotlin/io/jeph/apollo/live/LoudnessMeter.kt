package io.jeph.apollo.live

import java.nio.FloatBuffer
import kotlin.math.abs

/** WebRTC's samples are fractional, but on the scale of 16-bit ones. */
private const val LOUDEST_SAMPLE = 32_767f

/** 60 decibels below the loudest sample, where nobody hears anything next to speech. */
private const val INAUDIBLE_SAMPLE = LOUDEST_SAMPLE / 1_000

/**
 * Reports the loudest sample of every [chunksPerLevel] chunks, from 0 to 1, and lasting silence
 * once. WebRTC hands over 10 milliseconds of sound at a time.
 */
internal class LoudnessMeter(
    private val chunksPerLevel: Int,
    private val onLevel: (Float) -> Unit
) {
    private var loudest = 0f
    private var chunks = 0
    private var silent = false

    fun hear(samples: FloatBuffer) {
        while (samples.hasRemaining()) loudest = maxOf(loudest, abs(samples.get()))
        chunks++
        if (chunks < chunksPerLevel) return
        val wasSilent = silent
        silent = loudest < INAUDIBLE_SAMPLE
        val level = if (silent) 0f else (loudest / LOUDEST_SAMPLE).coerceAtMost(1f)
        if (!silent || !wasSilent) onLevel(level)
        loudest = 0f
        chunks = 0
    }
}
