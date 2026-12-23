package io.jeph.apollo.assistant.orb

import kotlin.math.exp

internal enum class OrbMood(val drift: Float, val spin: Float, val calm: Boolean = false) {
    RESTING(drift = 0.16f, spin = 0.05f, calm = true),
    LISTENING(drift = 0.45f, spin = 0.15f),
    WORKING(drift = 0.5f, spin = 2.6f),
    SPEAKING(drift = 0.4f, spin = 0.2f),
    UNREAD(drift = 0.16f, spin = 0.05f, calm = true)
}

internal class OrbMotion {
    var mood = OrbMood.RESTING
        set(value) {
            field = value
            calmSeconds = 0f
        }
    var mirrored = false
        set(value) {
            if (field != value) calmSeconds = 0f
            field = value
        }
    var level = 0f
        set(value) {
            field = value.coerceIn(0f, 1f)
        }

    var time = 2f
        private set
    var flow = 3f
        private set
    var swirl = 0.6f
        private set
    var working = 0f
        private set
    var speaking = 0f
        private set
    var unread = 0f
        private set
    var facing = 1f
        private set
    val heard get() = listening * (QUIET + (1f - QUIET) * voice)
    val settled get() = calmSeconds >= SETTLE_SECONDS

    private var listening = 0f
    private var voice = 0f
    private var drift = mood.drift
    private var spin = mood.spin
    private var calmSeconds = 0f

    fun advance(elapsedMs: Long) {
        val seconds = elapsedMs.coerceAtMost(MAX_STEP_MS) / MILLIS_PER_SECOND
        if (mood.calm) calmSeconds += seconds
        blend(easing(MOOD_RATE, seconds), easing(VOICE_RATE, seconds))
        val moving = seconds * ((SETTLE_SECONDS - calmSeconds) / SLOWDOWN_SECONDS).coerceIn(0f, 1f)
        time += moving
        flow += drift * moving
        swirl += spin * moving
    }

    fun jumpToMood() = blend(1f, 1f)

    private fun blend(moodEase: Float, voiceEase: Float) {
        listening += (weight(OrbMood.LISTENING) - listening) * moodEase
        working += (weight(OrbMood.WORKING) - working) * moodEase
        speaking += (weight(OrbMood.SPEAKING) - speaking) * moodEase
        unread += (weight(OrbMood.UNREAD) - unread) * moodEase
        facing += ((if (mirrored) -1f else 1f) - facing) * moodEase
        drift += (mood.drift - drift) * moodEase
        spin += (mood.spin - spin) * moodEase
        voice += (level - voice) * voiceEase
    }

    private fun weight(target: OrbMood) = if (mood == target) 1f else 0f

    private fun easing(rate: Float, seconds: Float) = 1f - exp(-rate * seconds)

    private companion object {
        const val MILLIS_PER_SECOND = 1_000f
        const val MAX_STEP_MS = 50L
        const val MOOD_RATE = 7f
        const val VOICE_RATE = 12f
        const val QUIET = 0.35f
        const val SETTLE_SECONDS = 4f
        const val SLOWDOWN_SECONDS = 1f
    }
}
