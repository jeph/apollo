package io.jeph.apollo.assistant.orb

internal enum class LiveLook(val mood: OrbMood) {
    RESTING(OrbMood.RESTING),
    LISTENING(OrbMood.LISTENING),
    TALKING(OrbMood.SPEAKING),
    RESULT_NEXT(OrbMood.RESTING),
    MUTED(OrbMood.RESTING)
}

/** What the bubble shows during a Live call. A droplet circles it while Hermes is working. */
internal data class BubbleLook(val look: LiveLook, val isHermesWorking: Boolean)
