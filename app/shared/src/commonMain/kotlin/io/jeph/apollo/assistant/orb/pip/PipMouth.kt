package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Fade
import io.jeph.apollo.assistant.orb.easing
import io.jeph.apollo.assistant.orb.followVoice
import kotlin.math.exp

enum class MouthShape(internal val uniform: PipUniform) {
    HUM(PipUniform.MOUTH_HUM),
    OH(PipUniform.MOUTH_OH),
    TALK(PipUniform.MOUTH_TALK),
    GRIN(PipUniform.MOUTH_GRIN),
    TIGHT(PipUniform.MOUTH_TIGHT)
}

/**
 * Moves from shape to shape, and smiles without one. While it talks, it opens with the syllables of
 * the voice. It goes by the loudest sound of the last moments, so quiet words move it as much as
 * loud ones.
 */
class PipMouth(shape: () -> MouthShape?) {
    private val shares = MouthShape.entries.map { Fade { shape() == it } }
    private var loudest = FAINT

    /** From 0 when it is shut to 1. */
    var opening = 0f
        private set

    val moving get() = shares.any { it.moving }

    operator fun get(shape: MouthShape) = shares[shape.ordinal].shown

    fun follow(level: Float, seconds: Float) {
        loudest = maxOf(level, FAINT, loudest * exp(-FORGETTING * seconds))
        val share = level / loudest
        // Between two syllables the voice only gets a bit quieter, and squaring shows that better.
        opening = followVoice(opening, share * share, seconds, OPENING_RATE, CLOSING_RATE)
        val ease = easing(SHAPE_RATE, seconds)
        shares.forEach { it.advance(ease) }
    }

    fun jump() {
        loudest = FAINT
        opening = 0f
        shares.forEach(Fade::jump)
    }
}

/** It never opens fully for sounds that are quieter than this. */
private const val FAINT = 0.15f

// Per second.
private const val FORGETTING = 1.7f
private const val OPENING_RATE = 36f
private const val CLOSING_RATE = 24f

/** A change of shape takes about a tenth of a second. */
private const val SHAPE_RATE = 36f
