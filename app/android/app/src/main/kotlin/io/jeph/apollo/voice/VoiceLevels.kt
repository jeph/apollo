package io.jeph.apollo.voice

import java.nio.ShortBuffer
import kotlin.math.sqrt

internal class VoiceLevels(bars: Int, private val durationUs: Long) {
    private val squares = DoubleArray(bars)
    private val counts = LongArray(bars)

    init {
        require(durationUs > 0)
    }

    fun add(positionUs: Long, samples: ShortBuffer) {
        val bar = (positionUs * squares.size / durationUs).toInt().coerceIn(squares.indices)
        counts[bar] += samples.remaining().toLong()
        while (samples.hasRemaining()) {
            val level = samples.get() / -Short.MIN_VALUE.toDouble()
            squares[bar] += level * level
        }
    }

    fun toDoubleArray() = DoubleArray(squares.size) { bar ->
        if (counts[bar] == 0L) 0.0 else sqrt(squares[bar] / counts[bar])
    }
}
