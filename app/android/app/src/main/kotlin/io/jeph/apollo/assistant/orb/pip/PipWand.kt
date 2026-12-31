package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Fade
import io.jeph.apollo.assistant.orb.easing
import kotlin.math.cos
import kotlin.math.sin

/** Stars that fly off the tip of the wand, which is at [from] when they do. */
internal class Sparks(val from: Spot, val count: Int, private val startsAt: Double) {
    /** In seconds, and negative before they start. */
    fun age(now: Double) = (now - startsAt).toFloat()
}

/**
 * The magic wand that Pip takes out when Skydive does something. He flicks it once, and only nods
 * with it for what follows shortly after. Skydive often acts while the user still talks, so the
 * wand waits a little for the hand at his ear. Sides are as at the right edge of the screen.
 */
internal class PipWand(private val isHandFree: () -> Boolean) {
    // It counts for as long as the device is on, which is too much for the digits of a Float.
    private var time = 0.0
    private var isCast = false
    private var waitsUntil = LONG_AGO
    private var staysUntil = LONG_AGO
    private var flickedAt = LONG_AGO
    private var noddedAt = LONG_AGO
    private val sinceFlick get() = (time - flickedAt).toFloat()
    private val sinceNod get() = (time - noddedAt).toFloat()
    private val fade = Fade { isHandFree() && time < staysUntil }
    private val pending = mutableListOf<Sparks>()

    /** Those that may be in the air. */
    val sparks: List<Sparks> get() = pending

    /** From 0 to 1. */
    val shown get() = fade.shown
    val moving get() = fade.moving || sinceFlick < FLICK_SECONDS || sinceNod < NOD_SECONDS

    /** It is in the hand or waits for it. */
    val isWanted get() = isCast || time < maxOf(waitsUntil, staysUntil)
    val isOut get() = isWanted || shown > 0f || pending.isNotEmpty()

    /** How far it is turned from pointing to the right, in radians. */
    val angle get() = ANGLE.at(sinceFlick) + NOD.at(sinceNod)
    val besideX get() = HAND_X.at(sinceFlick)
    val besideY get() = HAND_Y.at(sinceFlick)
    val lean get() = shown * LEAN.at(sinceFlick)
    val squash get() = shown * SQUASH.at(sinceFlick)
    val rise get() = shown * RISE.at(sinceFlick)
    val gazeX get() = shown * GAZE_X.at(sinceFlick)
    val gazeY get() = shown * GAZE_Y.at(sinceFlick)
    val joy get() = shown * JOY.at(sinceFlick)

    /** Skydive does something. */
    fun cast() {
        isCast = true
    }

    fun age(sparks: Sparks) = sparks.age(time)

    fun advance(seconds: Float, step: Float) {
        time += seconds
        if (isCast) waitsUntil = time + WAITS
        isCast = false
        when {
            !isHandFree() -> staysUntil = LONG_AGO
            time < waitsUntil -> wave()
        }
        pending.removeAll { it.age(time) !in earliest..SPARKS_LAST }
        fade.advance(easing(TAKE_OUT_RATE, step))
    }

    fun jump() {
        isCast = false
        waitsUntil = LONG_AGO
        staysUntil = LONG_AGO
        flickedAt = LONG_AGO
        noddedAt = LONG_AGO
        pending.clear()
        fade.jump()
    }

    /** Once the hand is needed for something else, the wand has no more sparks to give. */
    private val earliest get() = if (isHandFree()) -FLICK_SPARKS_AFTER else 0f

    private fun wave() {
        waitsUntil = LONG_AGO
        staysUntil = time + PUT_AWAY_AFTER
        if (sinceFlick < SHORTEST_GAP) {
            noddedAt = time
            pending += Sparks(NODDED_TIP, NOD_SPARKS, time + NOD_SPARKS_AFTER)
        } else {
            flickedAt = time
            pending += Sparks(FLICKED_TIP, FLICK_SPARKS, time + FLICK_SPARKS_AFTER)
        }
    }
}

/** From the middle of the hand to the middle of the star, in radii of the bubble. */
internal const val WAND_LENGTH = 0.68f

/** In seconds. No spark flies for longer. */
internal const val SPARKS_LAST = 0.95f

// In seconds.
private const val LONG_AGO = -1_000.0
private const val PUT_AWAY_AFTER = 2f
private const val WAITS = 2f
private const val SHORTEST_GAP = 1.2f
private const val FLICK_SECONDS = 1.3f
private const val NOD_SECONDS = 0.4f
private const val FLICK_SPARKS_AFTER = 0.24f
private const val NOD_SPARKS_AFTER = 0.12f

private const val FLICK_SPARKS = 8
private const val NOD_SPARKS = 3

/** Per second. It is out before the flick strikes. */
private const val TAKE_OUT_RATE = 16f

private val HELD = PipPose.CAST.inner.turned
private val NODDED_TIP = tip(HELD, angle = 2.37f)
private val FLICKED_TIP = tip(Spot(x = HELD.x - 0.09f, y = HELD.y + 0.02f), angle = 2.97f)

private fun tip(hand: Spot, angle: Float) =
    Spot(hand.x + WAND_LENGTH * cos(angle), hand.y + WAND_LENGTH * sin(angle))

// He swings back, strikes and settles. Seconds since the flick or the nod.
private val ANGLE = path(
    Stop(at = 0f, value = 1.92f),
    Stop(at = 0.14f, value = 1.47f),
    Stop(at = 0.27f, value = 2.97f),
    Stop(at = 0.42f, value = 2.79f),
    Stop(at = 0.8f, value = 1.92f)
)
private val NOD = hold(from = 0f, to = 0.26f, soft = 0.12f, size = 0.45f)
private val HAND_X = path(
    Stop(at = 0f, value = 0f),
    Stop(at = 0.14f, value = 0.07f),
    Stop(at = 0.27f, value = -0.09f),
    Stop(at = 0.45f, value = -0.05f),
    Stop(at = 0.8f, value = 0f)
)
private val HAND_Y = path(
    Stop(at = 0f, value = 0f),
    Stop(at = 0.14f, value = 0.22f),
    Stop(at = 0.27f, value = 0.02f),
    Stop(at = 0.45f, value = -0.02f),
    Stop(at = 0.8f, value = 0f)
)
private val LEAN = path(
    Stop(at = 0f, value = 0f),
    Stop(at = 0.14f, value = -0.06f),
    Stop(at = 0.27f, value = 0.1f),
    Stop(at = 0.5f, value = 0.06f),
    Stop(at = 0.9f, value = 0f)
)
private val SQUASH = path(
    Stop(at = 0f, value = 0f),
    Stop(at = 0.13f, value = 0.07f),
    Stop(at = 0.27f, value = -0.05f),
    Stop(at = 0.45f, value = 0.02f),
    Stop(at = 0.6f, value = 0f)
)
private val RISE = path(
    Stop(at = 0f, value = 0f),
    Stop(at = 0.14f, value = -0.03f),
    Stop(at = 0.27f, value = 0.05f),
    Stop(at = 0.6f, value = 0f)
)
private val GAZE_X = hold(from = 0f, to = 1.3f, soft = 0.27f, softEnd = 0.3f, size = -0.13f)
private val GAZE_Y = hold(from = 0f, to = 0.27f, soft = 0.12f, size = 0.05f)
private val JOY = hold(from = 0.2f, to = 1.3f, soft = 0.1f, softEnd = 0.4f)
