package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Fade
import io.jeph.apollo.assistant.orb.easing
import io.jeph.apollo.assistant.orb.pip.IdlePart.BLINK
import io.jeph.apollo.assistant.orb.pip.IdlePart.DOZE_INNER
import io.jeph.apollo.assistant.orb.pip.IdlePart.DOZE_OUTER
import io.jeph.apollo.assistant.orb.pip.IdlePart.DREAM_ONE
import io.jeph.apollo.assistant.orb.pip.IdlePart.DREAM_TWO
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_APART
import io.jeph.apollo.assistant.orb.pip.IdlePart.HANDS_UP
import io.jeph.apollo.assistant.orb.pip.IdlePart.LEAN
import io.jeph.apollo.assistant.orb.pip.IdlePart.RISE
import io.jeph.apollo.assistant.orb.pip.IdlePart.SQUASH

/** Falls asleep slowly and wakes up at once. */
internal class PipSleep {
    var isAsleep = false
    private val fade = Fade { isAsleep }
    private var slept = 0f

    /** Seconds since something woke it with a start, until it is over that. */
    private var startled: Float? = null

    /** From 0 while it is awake to 1 while it sleeps. */
    val depth get() = fade.shown
    val isStartled get() = startled != null
    val isGasping get() = startled?.let { it < GASP } == true
    val moving get() = fade.moving || isStartled

    fun startle() {
        isAsleep = false
        startled = 0f
    }

    fun advance(seconds: Float) {
        startled = startled?.plus(seconds)?.takeIf { it < WAKING_LENGTH }
        fade.advance(easing(if (isAsleep) FALLING_ASLEEP_RATE else WAKING_RATE, seconds))
        slept = if (depth > 0f) slept + seconds else 0f
    }

    fun jump() {
        startled = null
        slept = 0f
        fade.jump()
    }

    /** The [jolts] of waking up go on although it isn't at rest any more. */
    fun pose(shares: FloatArray, jolts: FloatArray) {
        if (depth > 0f) {
            SLEEPING.forEach { shares.add(it, slept, size = depth) }
            DREAMING.forEach { shares.add(it, slept) }
        }
        startled?.let { seconds -> WAKING.forEach { jolts.add(it, seconds) } }
    }
}

private fun steady(size: Float) = Curve { size }

/** Goes evenly from 0 to 1, over and over. */
private fun drift(from: Float) = Curve { if (it < from) 0f else (it - from) / DRIFT % 1 }

private val SLEEPING = listOf(
    Track(steady(1f), DOZE_INNER, DOZE_OUTER),
    Track(steady(0.1f), LEAN),
    Track(steady(0.07f), SQUASH),
    Track(steady(-0.05f), HANDS_UP)
)

/** The z's that rise from it, the first one once its eyes are shut. */
private val DREAMING = listOf(
    Track(drift(from = 2.6f), DREAM_ONE),
    Track(drift(from = 4.8f), DREAM_TWO)
)

private val WAKING = listOf(
    Track(jolt(from = 0f, size = -0.1f), SQUASH),
    Track(jolt(from = 0f, size = 0.06f), RISE),
    Track(jolt(from = 0f, size = 0.2f), HANDS_UP),
    Track(jolt(from = 0f, size = 0.05f), HANDS_APART),
    Track(blinkAt(start = 0.95f), BLINK),
    Track(blinkAt(start = 1.25f), BLINK)
)

// In seconds.
private const val DRIFT = 4.4f
private const val WAKING_LENGTH = 1.5f
private const val GASP = 0.8f

// Per second. It takes about three seconds to fall asleep, and a moment to wake up.
private const val FALLING_ASLEEP_RATE = 1.4f
private const val WAKING_RATE = 24f
