package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.pip.IdlePart.BLINK
import io.jeph.apollo.assistant.orb.pip.IdlePart.DOZE_INNER
import io.jeph.apollo.assistant.orb.pip.IdlePart.DOZE_OUTER
import io.jeph.apollo.assistant.orb.pip.IdlePart.DREAM_ONE
import io.jeph.apollo.assistant.orb.pip.IdlePart.DREAM_TWO
import io.jeph.apollo.assistant.orb.pip.IdlePart.GAZE_X
import io.jeph.apollo.assistant.orb.pip.IdlePart.GAZE_Y
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_APART
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_ASIDE
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_RAISED
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_UP
import io.jeph.apollo.assistant.orb.pip.IdlePart.INNER_X
import io.jeph.apollo.assistant.orb.pip.IdlePart.INNER_Y
import io.jeph.apollo.assistant.orb.pip.IdlePart.JOY_INNER
import io.jeph.apollo.assistant.orb.pip.IdlePart.JOY_OUTER
import io.jeph.apollo.assistant.orb.pip.IdlePart.LEAN
import io.jeph.apollo.assistant.orb.pip.IdlePart.RISE
import io.jeph.apollo.assistant.orb.pip.IdlePart.RUB
import io.jeph.apollo.assistant.orb.pip.IdlePart.SNORE
import io.jeph.apollo.assistant.orb.pip.IdlePart.SQUASH
import io.jeph.apollo.assistant.orb.pip.IdlePart.YAWN

/** What a move can move. Sides and directions are as at the right edge of the screen. */
internal enum class IdlePart {
    LEAN,
    RISE,
    SQUASH,
    GAZE_X,
    GAZE_Y,
    BLINK,
    JOY_INNER,
    JOY_OUTER,
    DOZE_INNER,
    DOZE_OUTER,
    YAWN,
    HANDS_APART,
    HANDS_ASIDE,
    HANDS_UP,
    INNER_X,
    INNER_Y,
    HANDS_RAISED,
    RUB,
    DREAM_ONE,
    DREAM_TWO,
    SNORE
}

/** The curves of all tracks for the same part add up. */
internal class Track(val curve: Curve, vararg val parts: IdlePart)

/** Adds what the [track] does this many [seconds] in to the share of each [IdlePart]. */
internal fun FloatArray.add(track: Track, seconds: Float, size: Float = 1f) {
    val share = size * track.curve.at(seconds)
    for (part in track.parts) this[part.ordinal] += share
}

/**
 * What Pip does now and then while nothing goes on. None may look like a hand at its chin or its
 * ear, a single raised hand or covered ears, because those mean something.
 */
internal enum class IdleMove(
    val seconds: Float,
    vararg val tracks: Track,
    val isSleepy: Boolean = false,
    val isRare: Boolean = false
) {
    HAPPY_EYES(
        seconds = 1.9f,
        Track(hold(from = 0.1f, to = 1.7f, soft = 0.25f), JOY_INNER, JOY_OUTER),
        Track(hold(from = 0.1f, to = 1.7f, soft = 0.25f, size = 0.05f), LEAN)
    ),
    SLOW_BLINK(
        seconds = 2.4f,
        Track(hold(from = 0.1f, to = 2.2f, soft = 0.6f), DOZE_INNER, DOZE_OUTER),
        Track(hold(from = 0.1f, to = 2.2f, soft = 0.6f, size = 0.03f), LEAN)
    ),
    WINK(
        seconds = 1.5f,
        Track(hold(from = 0.1f, to = 1.2f, soft = 0.2f), JOY_OUTER),
        Track(hold(from = 0.1f, to = 1.2f, soft = 0.2f, size = -0.1f), LEAN)
    ),
    TILT(
        seconds = 2.7f,
        Track(hold(from = 0.05f, to = 2.6f, soft = 0.5f, size = 0.26f), LEAN),
        Track(blinkAt(start = 1.2f), BLINK)
    ),
    LOOK_AROUND(
        seconds = 3.1f,
        Track(hold(from = 0.1f, to = 1.45f, soft = 0.28f, size = -0.2f), GAZE_X),
        Track(hold(from = 0.1f, to = 1.45f, soft = 0.28f, size = -0.1f), GAZE_Y),
        Track(hold(from = 0.1f, to = 1.45f, soft = 0.28f, size = 0.07f), LEAN),
        Track(hold(from = 1.25f, to = 2.8f, soft = 0.28f, size = 0.1f), GAZE_X),
        Track(hold(from = 1.25f, to = 2.8f, soft = 0.28f, size = 0.15f), GAZE_Y),
        Track(hold(from = 1.25f, to = 2.8f, soft = 0.28f, size = -0.07f), LEAN),
        Track(blinkAt(start = 0.1f), BLINK),
        Track(blinkAt(start = 2.6f), BLINK)
    ),
    READ_ALONG(
        seconds = 4.2f,
        Track(
            path(
                Stop(at = 0.1f, value = 0f),
                Stop(at = 0.5f, value = -0.24f),
                Stop(at = 1.7f, value = -0.06f),
                Stop(at = 2f, value = -0.24f),
                Stop(at = 3.2f, value = -0.06f),
                Stop(at = 3.7f, value = 0f)
            ),
            GAZE_X
        ),
        Track(
            path(
                Stop(at = 0.1f, value = 0f),
                Stop(at = 0.5f, value = -0.06f),
                Stop(at = 1.7f, value = -0.06f),
                Stop(at = 2f, value = -0.13f),
                Stop(at = 3.2f, value = -0.13f),
                Stop(at = 3.7f, value = 0f)
            ),
            GAZE_Y
        ),
        Track(hold(from = 0.1f, to = 3.7f, soft = 0.5f, size = 0.06f), LEAN),
        Track(blinkAt(start = 3.3f), BLINK)
    ),
    DEEP_BREATH(
        seconds = 3.8f,
        Track(
            path(
                Stop(at = 0.1f, value = 0f),
                Stop(at = 1.5f, value = -0.075f),
                Stop(at = 1.8f, value = -0.075f),
                Stop(at = 2.9f, value = 0.03f),
                Stop(at = 3.7f, value = 0f)
            ),
            SQUASH
        ),
        Track(hold(from = 0.5f, to = 3.1f, soft = 0.5f), DOZE_INNER, DOZE_OUTER),
        Track(hold(from = 1.8f, to = 2.9f, soft = 0.25f, size = 0.16f), YAWN),
        Track(hold(from = 0.1f, to = 2.6f, soft = 1f, size = 0.03f), HANDS_APART),
        Track(hold(from = 0.1f, to = 2.6f, soft = 1f, size = 0.09f), HANDS_UP)
    ),
    GET_COMFY(
        seconds = 2.6f,
        Track(
            hold(from = 0.1f, to = 1.5f, soft = 0.3f) * wave(speed = 9.5f, size = 0.085f),
            LEAN
        ),
        Track(hold(from = 0.1f, to = 1.5f, soft = 0.3f, size = 0.03f), SQUASH),
        Track(hold(from = 1.1f, to = 2.5f, soft = 0.35f, size = 0.05f), SQUASH),
        Track(hold(from = 1.1f, to = 2.5f, soft = 0.35f), JOY_INNER, JOY_OUTER)
    ),
    SWING_HANDS(
        seconds = 3.4f,
        Track(SWINGING.scaled(by = 0.035f), LEAN),
        Track(SWINGING.scaled(by = 0.1f), HANDS_ASIDE),
        Track((SWINGING * SWINGING).scaled(by = 0.06f), HANDS_UP)
    ),
    BIG_STRETCH(
        seconds = 3.1f,
        Track(STRETCHING, HANDS_RAISED),
        Track(STRETCHING * wave(speed = 4f, size = 0.04f), LEAN),
        Track(hold(from = 0f, to = 0.6f, soft = 0.3f, size = 0.05f), SQUASH),
        Track(STRETCHING.scaled(by = -0.07f), SQUASH),
        Track(spring(from = 2.3f, size = 0.035f, speed = 14f), SQUASH),
        Track(hold(from = 0.4f, to = 2.3f, soft = 0.25f), JOY_INNER, JOY_OUTER),
        isRare = true
    ),

    HEAVY_EYELIDS(
        seconds = 5f,
        Track(
            path(
                Stop(at = 0.1f, value = 0f),
                Stop(at = 1.3f, value = 0.55f),
                Stop(at = 1.8f, value = 0.3f),
                Stop(at = 3.1f, value = 0.75f),
                Stop(at = 3.5f, value = 0.25f),
                Stop(at = 4.2f, value = 0f)
            ),
            DOZE_INNER,
            DOZE_OUTER
        ),
        Track(hold(from = 0.3f, to = 4.1f, soft = 1f, size = 0.03f), SQUASH),
        Track(blinkAt(start = 4.4f), BLINK),
        isSleepy = true
    ),
    BIG_YAWN(
        seconds = 3.4f,
        Track(YAWNING, YAWN),
        Track(YAWNING.scaled(by = -0.09f), LEAN),
        Track(YAWNING.scaled(by = -0.05f), SQUASH),
        Track(YAWNING.scaled(by = 0.02f), HANDS_APART),
        Track(YAWNING.scaled(by = 0.07f), HANDS_UP),
        Track(hold(from = 0.2f, to = 2.5f, soft = 0.5f), DOZE_INNER, DOZE_OUTER),
        Track(blinkAt(start = 2.8f), BLINK),
        isSleepy = true
    ),
    RUB_EYE(
        seconds = 3.4f,
        Track(hold(from = 0.15f, to = 2.6f, soft = 0.5f), RUB),
        Track(
            hold(from = 0.15f, to = 2.6f, soft = 0.5f) *
                wave(speed = 9f, size = 0.045f, from = 0.17f),
            INNER_X
        ),
        Track(
            hold(from = 0.15f, to = 2.6f, soft = 0.5f) * wave(speed = 9f, size = 0.035f),
            INNER_Y
        ),
        Track(hold(from = 0.15f, to = 2.6f, soft = 0.5f, size = 0.08f), LEAN),
        Track(hold(from = 0.3f, to = 2.9f, soft = 0.35f), DOZE_INNER),
        Track(hold(from = 0.3f, to = 2.7f, soft = 0.5f, size = 0.6f), DOZE_OUTER),
        Track(blinkAt(start = 3f), BLINK),
        isSleepy = true
    ),
    NOD_OFF(
        seconds = 4.8f,
        Track(NODDING.scaled(by = 1.2f), DOZE_INNER, DOZE_OUTER),
        Track(NODDING.scaled(by = 0.18f), LEAN),
        Track(NODDING.scaled(by = 0.06f), SQUASH),
        Track(NODDING.scaled(by = -0.04f), HANDS_UP),
        Track(jolt(from = 3.2f, size = -0.07f), SQUASH),
        Track(jolt(from = 3.2f, size = 0.04f), RISE),
        Track(jolt(from = 3.2f, size = 0.13f), HANDS_UP),
        Track(blinkAt(start = 3.8f), BLINK),
        Track(blinkAt(start = 4.1f), BLINK),
        isSleepy = true
    ),
    SHORT_NAP(
        seconds = 6.4f,
        Track(NAPPING, DOZE_INNER, DOZE_OUTER),
        Track(NAPPING.scaled(by = 0.1f), LEAN),
        Track(NAPPING.scaled(by = 0.045f), SQUASH),
        Track(NAPPING * wave(speed = 2.6f, size = -0.035f, from = 1f), SQUASH),
        Track(NAPPING.scaled(by = -0.04f), HANDS_UP),
        Track(ramp(from = 1.6f, seconds = 1.9f), DREAM_ONE),
        Track(ramp(from = 3.3f, seconds = 1.9f), DREAM_TWO),
        isSleepy = true
    ),
    ONE_EYE_OPEN(
        seconds = 5f,
        Track(hold(from = 0.1f, to = 4.7f, soft = 0.6f), DOZE_INNER, DOZE_OUTER),
        Track(hold(from = 2f, to = 3.3f, soft = 0.3f, size = -0.8f), DOZE_OUTER),
        Track(hold(from = 0.1f, to = 4.7f, soft = 0.6f, size = 0.07f), LEAN),
        Track(hold(from = 2f, to = 3.3f, soft = 0.3f, size = -0.06f), LEAN),
        Track(hold(from = 0.1f, to = 4.7f, soft = 0.6f, size = 0.04f), SQUASH),
        isSleepy = true
    ),
    MELT(
        seconds = 4.6f,
        Track(MELTING.scaled(by = 0.15f), SQUASH),
        Track(spring(from = 3.6f, size = -0.03f, speed = 13f), SQUASH),
        Track(MELTING.scaled(by = 0.8f), DOZE_INNER, DOZE_OUTER),
        Track(MELTING.scaled(by = -0.02f), HANDS_APART),
        Track(MELTING.scaled(by = -0.09f), HANDS_UP),
        Track(blinkAt(start = 3.9f), BLINK),
        isSleepy = true
    ),
    LEAN_ON_THE_EDGE(
        seconds = 5.6f,
        Track(LEANING.scaled(by = -0.24f), LEAN),
        Track(LEANING.scaled(by = 0.03f), SQUASH),
        Track(LEANING * wave(speed = 2.6f, size = -0.025f, from = 1f), SQUASH),
        Track(LEANING.scaled(by = 0.03f), HANDS_ASIDE),
        Track(hold(from = 0.5f, to = 5.1f, soft = 0.7f), DOZE_INNER, DOZE_OUTER),
        isSleepy = true
    ),
    SNORE_BUBBLE(
        seconds = 5.4f,
        Track(SNORING, SNORE),
        Track(SNORING.scaled(by = -0.2f), SQUASH),
        Track(hold(from = 0.1f, to = 4.7f, soft = 0.7f, size = 0.05f), SQUASH),
        Track(hold(from = 4.3f, to = 4.9f, soft = 0.15f, size = -0.04f), SQUASH),
        Track(hold(from = 0.1f, to = 4.7f, soft = 0.7f, size = 0.08f), LEAN),
        Track(
            hold(from = 0.1f, to = 4.6f, soft = 0.7f, softEnd = 0.25f),
            DOZE_INNER,
            DOZE_OUTER
        ),
        Track(blinkAt(start = 4.85f), BLINK),
        isSleepy = true
    ),
    SHAKE_AWAKE(
        seconds = 3.2f,
        Track(
            path(
                Stop(at = 0.1f, value = 0f),
                Stop(at = 1.3f, value = 0.7f),
                Stop(at = 1.6f, value = 1f),
                Stop(at = 2.1f, value = 1f),
                Stop(at = 2.4f, value = 0f)
            ),
            DOZE_INNER,
            DOZE_OUTER
        ),
        Track(SHAKING.scaled(by = 0.07f), LEAN),
        Track(SHAKING.scaled(by = 0.05f), GAZE_X),
        Track(SHAKING.scaled(by = 0.03f), HANDS_ASIDE),
        Track(blinkAt(start = 2.7f), BLINK),
        isSleepy = true
    )
}

private val SWINGING = hold(from = 0.1f, to = 3.3f, soft = 0.7f) * wave(speed = 5.2f)
private val STRETCHING = hold(from = 0.3f, to = 2.3f, soft = 0.7f, softEnd = 0.4f)
private val YAWNING = hold(from = 0.25f, to = 2.3f, soft = 0.8f, softEnd = 0.5f)
private val NODDING = path(
    Stop(at = 0.2f, value = 0f),
    Stop(at = 2.6f, value = 0.75f),
    Stop(at = 3f, value = 1f),
    Stop(at = 3.2f, value = 1f),
    Stop(at = 3.34f, value = 0f)
)
private val NAPPING = hold(from = 0.1f, to = 6f, soft = 0.8f)
private val MELTING = path(
    Stop(at = 0.2f, value = 0f),
    Stop(at = 2.5f, value = 1f),
    Stop(at = 3.1f, value = 1f),
    Stop(at = 3.6f, value = 0f)
)
private val LEANING = hold(from = 0.1f, to = 5.3f, soft = 0.9f)
private val SNORING = path(
    Stop(at = 1f, value = 0f),
    Stop(at = 1.9f, value = 0.13f),
    Stop(at = 2.7f, value = 0.07f),
    Stop(at = 4.2f, value = 0.21f),
    Stop(at = 4.3f, value = 0.21f),
    Stop(at = 4.34f, value = 0f)
)
private val SHAKING =
    hold(from = 1.5f, to = 2.3f, soft = 0.25f) * wave(speed = 21f, from = 1.5f)
