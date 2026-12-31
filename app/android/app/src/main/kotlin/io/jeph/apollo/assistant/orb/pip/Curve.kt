package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.smooth
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.sin

/** How strong something is this many seconds into a move. */
internal fun interface Curve {
    fun at(seconds: Float): Float
}

internal operator fun Curve.times(other: Curve) = Curve { at(it) * other.at(it) }

internal fun Curve.scaled(by: Float) = Curve { by * at(it) }

/** Comes softly and goes softly. */
internal fun hold(from: Float, to: Float, soft: Float, softEnd: Float = soft, size: Float = 1f) =
    Curve { size * smooth((it - from) / soft) * smooth((to - it) / softEnd) }

internal class Stop(val at: Float, val value: Float)

/** Goes softly from one stop to the next. */
internal fun path(vararg stops: Stop) = Curve { seconds ->
    val next = stops.indexOfFirst { it.at > seconds }
    when (next) {
        -1 -> stops.last().value

        0 -> stops.first().value

        else -> {
            val before = stops[next - 1]
            val after = stops[next]
            val share = smooth((seconds - before.at) / (after.at - before.at))
            before.value + (after.value - before.value) * share
        }
    }
}

internal fun wave(speed: Float, size: Float = 1f, from: Float = 0f) =
    Curve { size * sin((it - from) * speed) }

/** Wobbles back to rest. */
internal fun spring(from: Float, size: Float, speed: Float) = Curve {
    val since = it - from
    if (since < 0f) 0f else size * cos(since * speed) * exp(-SPRING_DAMPING * since)
}

/** Starts from rest, unlike a [spring]. */
internal fun bounce(from: Float, size: Float, speed: Float) =
    spring(from, size, speed) * ramp(from, seconds = 0.04f)

/** Jumps up at once and settles slowly. */
internal fun jolt(from: Float, size: Float) =
    hold(from = from, to = from + 1f, soft = 0.14f, softEnd = 0.85f, size = size)

/** Goes evenly from 0 to 1. */
internal fun ramp(from: Float, seconds: Float) = Curve { ((it - from) / seconds).coerceIn(0f, 1f) }

internal fun blinkAt(start: Float) = Curve { lid(it - start) }

/** How far the eyes are shut this many seconds into a blink. */
internal fun lid(elapsed: Float) = if (elapsed in 0f..BLINK) {
    (1 - cos(2 * PI.toFloat() * elapsed / BLINK)).div(2).pow(LID_EASE)
} else {
    0f
}

internal const val BLINK = 0.17f
private const val LID_EASE = 0.3f
private const val SPRING_DAMPING = 6f
