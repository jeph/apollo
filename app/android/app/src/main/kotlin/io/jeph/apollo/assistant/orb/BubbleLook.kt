package io.jeph.apollo.assistant.orb

/** How far a Live bubble's crown, stretch and glow reach from its centre, in dp. */
internal const val LIVE_REACH = 50

/** The light inside the bubble is [lit] while the call hears the user. */
internal enum class LiveLook(val mood: OrbMood, val lit: Boolean = true) {
    RESTING(OrbMood.RESTING, lit = false),
    LISTENING(OrbMood.LISTENING),
    TALKING(OrbMood.SPEAKING),
    RESULT_NEXT(OrbMood.RESTING),
    MUTED(OrbMood.RESTING, lit = false)
}

/** What the bubble shows during a Live call. A droplet circles it while Hermes is working. */
internal data class BubbleLook(val look: LiveLook, val isHermesWorking: Boolean)
