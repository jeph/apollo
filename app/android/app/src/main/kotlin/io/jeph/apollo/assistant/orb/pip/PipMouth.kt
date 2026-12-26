package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.followVoice
import kotlin.math.exp

/**
 * Opens with the syllables of the voice. It goes by the loudest sound of the last moments, so quiet
 * words move it as much as loud ones.
 */
internal class PipMouth {
    private var loudest = FAINT

    /** From 0 when it is shut to 1. */
    var opening = 0f
        private set

    fun follow(level: Float, seconds: Float) {
        loudest = maxOf(level, FAINT, loudest * exp(-FORGETTING * seconds))
        val share = level / loudest
        // Between two syllables the voice only gets a bit quieter, and squaring shows that better.
        opening = followVoice(opening, share * share, seconds, OPENING_RATE, CLOSING_RATE)
    }

    fun shut() {
        loudest = FAINT
        opening = 0f
    }
}

/** It never opens fully for sounds that are quieter than this. */
private const val FAINT = 0.15f

// Per second.
private const val FORGETTING = 1.7f
private const val OPENING_RATE = 36f
private const val CLOSING_RATE = 24f
