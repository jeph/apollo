package io.jeph.apollo.assistant.orb

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp

/** The share of the way to go in this time, the same in total at any frame rate. */
internal fun easing(rate: Float, seconds: Float) = 1f - exp(-rate * seconds)

/** Starts and ends softly on the way from 0 to 1. */
internal fun smooth(x: Float) = (1f - cos(x.coerceIn(0f, 1f) * PI.toFloat())) / 2

/** Follows how loud somebody is, quicker up than down. */
internal fun followVoice(
    shown: Float,
    level: Float,
    seconds: Float,
    riseRate: Float = VOICE_RISE_RATE,
    fallRate: Float = VOICE_FALL_RATE
) = shown + (level - shown) * easing(if (level > shown) riseRate else fallRate, seconds)

/** How much of something is shown, on its way to all or nothing of it. */
internal class Fade(private val isOn: () -> Boolean) {
    private val target get() = if (isOn()) 1f else 0f
    private var lead = 0f
    var shown = 0f
        private set
    val moving get() = shown != target || lead != target

    /** Follows a [lead] that is on its way itself, so it also starts softly and turns back softly. */
    fun advance(ease: Float) {
        lead += (target - lead) * ease
        shown += (lead - shown) * ease
        if (maxOf(abs(target - lead), abs(target - shown)) < NEAR) jump()
    }

    fun jump() {
        lead = target
        shown = target
    }
}

internal const val MILLIS_PER_SECOND = 1_000f
internal const val SILENT = 0.02f
private const val VOICE_RISE_RATE = 24f
private const val VOICE_FALL_RATE = 14f
private const val NEAR = 0.004f
