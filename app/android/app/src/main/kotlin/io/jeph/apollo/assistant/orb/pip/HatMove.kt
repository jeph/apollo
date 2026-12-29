package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.pip.IdlePart.BLINK
import io.jeph.apollo.assistant.orb.pip.IdlePart.GAZE_X
import io.jeph.apollo.assistant.orb.pip.IdlePart.GAZE_Y
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_APART
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_RAISED
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_UP
import io.jeph.apollo.assistant.orb.pip.IdlePart.JOY_INNER
import io.jeph.apollo.assistant.orb.pip.IdlePart.JOY_OUTER
import io.jeph.apollo.assistant.orb.pip.IdlePart.LEAN
import io.jeph.apollo.assistant.orb.pip.IdlePart.RISE
import io.jeph.apollo.assistant.orb.pip.IdlePart.SQUASH
import io.jeph.apollo.assistant.orb.pip.hat.HatPose
import io.jeph.apollo.assistant.orb.smooth
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.sin

/** Where a hat is this many seconds into a move, or null while it isn't there. */
internal fun interface HatPath {
    fun at(seconds: Float): HatPose?
}

/**
 * How Pip changes hats. Sides and directions are as at the right edge of the screen. Either hat can
 * be missing, so a move has to look right without it.
 */
internal enum class HatMove(
    val seconds: Float,
    vararg val tracks: Track,
    val takenOff: HatPath,
    val putOn: HatPath,
    /** How far it turns around to the left, in radians. */
    val spin: Curve = Curve { 0f },
    /** From 0 to 1 while stars fly off the hat. */
    val stars: Curve? = null
) {
    /** Throws the hat off, looks up and catches the next one. */
    TOSS(
        seconds = 1.5f,
        Track(hold(from = 0f, to = 0.24f, soft = 0.13f, softEnd = 0.09f, size = 0.13f), SQUASH),
        Track(hold(from = 0.17f, to = 0.5f, soft = 0.1f, softEnd = 0.2f, size = -0.07f), SQUASH),
        Track(bounce(from = CATCH, size = 0.17f, speed = 19f), SQUASH),
        Track(bounce(from = CATCH, size = -0.1f, speed = 17f), HANDS_UP),
        Track(
            hold(from = 0.14f, to = 0.5f, soft = 0.12f, softEnd = 0.2f, size = 0.75f),
            HANDS_RAISED
        ),
        Track(hold(from = 0.12f, to = 0.5f, soft = 0.12f, softEnd = 0.22f, size = 0.1f), LEAN),
        Track(hold(from = 0.2f, to = 0.55f, soft = 0.12f, softEnd = 0.2f, size = -0.14f), GAZE_X),
        Track(hold(from = 0.22f, to = 0.82f, soft = 0.14f, softEnd = 0.08f, size = 0.24f), GAZE_Y),
        Track(hold(from = 0.84f, to = 1.5f, soft = 0.12f, softEnd = 0.2f), JOY_INNER, JOY_OUTER),
        takenOff = ::thrownAway,
        putOn = ::caught
    ),

    /** Ducks, turns around once and has the next hat on. */
    TWIRL(
        seconds = 1.45f,
        Track(hold(from = 0f, to = 0.3f, soft = 0.14f, size = 0.08f), SQUASH),
        Track(TURNED_AWAY.scaled(by = 0.1f), SQUASH),
        Track(bounce(from = 0.74f, size = -0.08f, speed = 17f), SQUASH),
        Track(TURNED_AWAY.scaled(by = 0.12f), HANDS_UP),
        Track(TURNED_AWAY.scaled(by = 0.05f), HANDS_APART),
        Track(hold(from = 0.6f, to = 1.42f, soft = 0.08f, softEnd = 0.2f), JOY_INNER, JOY_OUTER),
        takenOff = { if (it < HALF_TURNED) turning(it) else null },
        putOn = { if (it < HALF_TURNED) null else turning(it) },
        spin = { seconds ->
            val windup = hold(from = 0f, to = 0.26f, soft = 0.14f, softEnd = 0.12f, size = 0.32f)
            2 * PI.toFloat() * hurry(turned(seconds)) - windup.at(seconds)
        }
    ),

    /** The hat is squashed flat and jumps up as the next one. */
    POP(
        seconds = 1.15f,
        Track(FLAT.scaled(by = 0.23f), SQUASH),
        Track(bounce(from = POPPED, size = -0.1f, speed = 18f), SQUASH),
        Track(hop(from = FLATTENED, to = 0.5f, size = 0.13f), RISE),
        Track(hold(from = 0.06f, to = 0.36f, soft = 0.1f, softEnd = 0.08f), BLINK),
        Track(FLAT.scaled(by = 0.06f), HANDS_APART),
        Track(FLAT.scaled(by = -0.05f), HANDS_UP),
        Track(
            hold(from = FLATTENED, to = 0.62f, soft = 0.08f, softEnd = 0.25f, size = 0.16f),
            HANDS_UP
        ),
        Track(hold(from = 0.32f, to = 1.1f, soft = 0.08f, softEnd = 0.2f), JOY_INNER, JOY_OUTER),
        takenOff = { if (it < FLATTENED) squashed(it) else null },
        putOn = { if (it < FLATTENED) null else squashed(it) },
        stars = { (it - FLATTENED) / 0.45f }
    )
}

/** Starts from rest, unlike a [spring]. */
private fun bounce(from: Float, size: Float, speed: Float) =
    spring(from, size, speed) * ramp(from, seconds = 0.04f)

private fun hop(from: Float, to: Float, size: Float) = Curve { seconds ->
    size * sin(PI.toFloat() * seconds.between(from, to))
}

/** From 0 to 1. */
private fun Float.between(from: Float, to: Float) = ((this - from) / (to - from)).coerceIn(0f, 1f)

private fun thrownAway(seconds: Float): HatPose? {
    val way = seconds.between(from = 0.17f, to = 0.57f)
    if (way == 1f) return null
    val size = 1 - smooth((way - 0.35f) / 0.65f)
    return HatPose(
        x = -1.25f * way,
        y = way * (1.75f - way),
        z = 0.3f * way,
        roll = 1.5f * way,
        size = size
    )
}

private fun caught(seconds: Float): HatPose? {
    val fallen = ((seconds - 0.48f) / (CATCH - 0.48f)).coerceAtMost(1f)
    if (fallen <= 0f) return null
    val size = 0.1f + 0.9f * smooth(fallen / 0.45f)
    val hop = hop(from = CATCH, to = 0.98f, size = 0.09f).at(seconds)
    val pressed = bounce(from = CATCH, size = 0.14f, speed = 21f).at(seconds)
    return HatPose(
        y = 1.35f * (1 - fallen * fallen) + hop,
        roll = 0.3f * (1 - fallen),
        size = size,
        wide = 1 + pressed / 2,
        tall = 1 - pressed
    )
}

private fun turned(seconds: Float) = seconds.between(from = 0.14f, to = 0.76f)

/** Starts and ends softly, and is fast in between. */
private fun hurry(x: Float) =
    if (2 * x < 1) (2 * x).pow(STEEPNESS) / 2 else 1 - (2 - 2 * x).pow(STEEPNESS) / 2

private fun turning(seconds: Float): HatPose {
    val ducked = TURNED_AWAY.at(seconds)
    val landed = bounce(from = 0.72f, size = 0.14f, speed = 19f).at(seconds)
    return HatPose(wide = 1 + 0.12f * ducked, tall = 1 - 0.3f * ducked + landed)
}

private fun squashed(seconds: Float): HatPose {
    val tall = 1 - 0.4f * FLAT.at(seconds) +
        bounce(from = POPPED, size = 0.26f, speed = 20f).at(seconds)
    return HatPose(wide = 1 + 0.3f * (1 - tall), tall = tall)
}

private val TURNED_AWAY = Curve { seconds ->
    val way = turned(seconds)
    if (way == 0f || way == 1f) 0f else exp(-((way - 0.5f) / 0.2f).pow(2))
}
private val FLAT = path(
    Stop(at = 0f, value = 0f),
    Stop(at = FLATTENED, value = 1f),
    Stop(at = POPPED, value = 0f)
)

// In seconds since the move began.
private const val CATCH = 0.78f
private const val HALF_TURNED = 0.45f
private const val FLATTENED = 0.24f
private const val POPPED = 0.3f

private const val STEEPNESS = 3
