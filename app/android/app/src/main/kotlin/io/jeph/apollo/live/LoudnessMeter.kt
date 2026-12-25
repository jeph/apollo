package io.jeph.apollo.live

import java.nio.FloatBuffer
import kotlin.math.abs

/** WebRTC hands over 10 milliseconds of sound at a time. */
private const val CHUNKS_PER_LEVEL = 10

/** WebRTC's samples are fractional, but on the scale of 16-bit ones. */
private const val LOUDEST_SAMPLE = 32_767f

/** Reports the loudest sample of every 100 milliseconds, from 0 to 1. */
internal class LoudnessMeter(private val onLevel: (Float) -> Unit) {
    private var loudest = 0f
    private var chunks = 0

    fun hear(samples: FloatBuffer) {
        while (samples.hasRemaining()) loudest = maxOf(loudest, abs(samples.get()))
        chunks++
        if (chunks < CHUNKS_PER_LEVEL) return
        onLevel((loudest / LOUDEST_SAMPLE).coerceAtMost(1f))
        loudest = 0f
        chunks = 0
    }
}
