package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.pip.IdlePart.BLINK
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_APART
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_UP
import io.jeph.apollo.assistant.orb.pip.IdlePart.JOY_INNER
import io.jeph.apollo.assistant.orb.pip.IdlePart.JOY_OUTER
import io.jeph.apollo.assistant.orb.pip.IdlePart.SQUASH

internal enum class PopMove(
    val seconds: Float,
    vararg val tracks: Track,
    /** 1 is its usual size. */
    val size: Curve
) {
    /** Pops up out of nothing, a bit too big, and is glad to be there. */
    IN(
        seconds = 0.95f,
        Track(bounce(from = 0.2f, size = -0.17f, speed = 19f), SQUASH),
        Track(hold(from = 0.1f, to = 0.5f, soft = 0.1f, softEnd = 0.2f, size = 0.17f), HANDS_UP),
        Track(
            hold(from = 0.08f, to = 0.45f, soft = 0.1f, softEnd = 0.18f, size = 0.07f),
            HANDS_APART
        ),
        Track(path(Stop(at = 0.1f, value = 1f), Stop(at = 0.2f, value = 0f)), BLINK),
        Track(hold(from = GLAD, to = 0.95f, soft = 0.1f, softEnd = 0.2f), JOY_INNER, JOY_OUTER),
        size = ::overshoot
    ),

    /** Takes a breath, shuts its eyes and pops away. */
    OUT(
        seconds = 0.5f,
        Track(hold(from = 0f, to = 0.2f, soft = 0.1f, size = 0.1f), SQUASH),
        Track(hold(from = 0.16f, to = 0.42f, soft = 0.1f, size = -0.1f), SQUASH),
        Track(hold(from = 0.1f, to = 0.5f, soft = 0.16f, size = 0.06f), HANDS_APART),
        Track(hold(from = 0.12f, to = 0.5f, soft = 0.16f, size = 0.1f), HANDS_UP),
        Track(path(Stop(at = 0.1f, value = 0f), Stop(at = 0.2f, value = 1f)), BLINK),
        size = { seconds ->
            val breath = hold(from = 0.05f, to = 0.36f, soft = 0.2f, softEnd = 0.05f, size = 0.13f)
            val gone = ramp(from = 0.28f, seconds = 0.16f).at(seconds)
            (1 + breath.at(seconds)) * (1 - gone * gone)
        }
    )
}

/** How Pip comes when a call starts without it, and goes when nothing keeps it afterwards. */
internal class PipPop {
    private val clock = MoveClock()
    var move: PopMove? = null
        private set
    val isPlaying get() = move != null
    val isLeaving get() = move == PopMove.OUT
    val size get() = move?.size?.at(clock.seconds) ?: 1f
    val isGrinning get() = move == PopMove.IN && clock.seconds in GLAD..CALM

    fun start(move: PopMove) {
        this.move = move
        clock.reset()
    }

    /** It stays gone until [stop], as its window can take a moment longer to go. */
    fun advance(seconds: Float) {
        val move = move ?: return
        clock.advance(seconds)
        if (move == PopMove.IN && clock.seconds >= move.seconds) stop()
    }

    fun stop() {
        move = null
        clock.reset()
    }

    fun pose(jolts: FloatArray) {
        move?.tracks?.forEach { jolts.add(it, clock.seconds) }
    }
}

private fun overshoot(seconds: Float): Float {
    val left = 1 - ramp(from = 0f, seconds = 0.34f).at(seconds)
    return 1 + left * left * (OVERSHOOT - (OVERSHOOT + 1) * left)
}

private const val OVERSHOOT = 2.6f

// In seconds since the move began.
private const val GLAD = 0.34f
private const val CALM = 0.75f
