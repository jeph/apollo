package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.DOCK_REACH

/** How far a Live bubble's stretch and glow reach from its centre, in dp. */
internal const val LIVE_REACH = 50

/** The light inside the bubble is [lit] while the call hears the user, who may be muted. */
internal enum class LiveLook(val mood: OrbMood, val lit: Boolean = true) {
    RESTING(OrbMood.RESTING, lit = false),
    LISTENING(OrbMood.RESTING),
    TALKING(OrbMood.SPEAKING),
    RESULT_NEXT(OrbMood.RESTING)
}

/**
 * What the bubble shows during a Live call. A droplet circles it while Hermes is working. It is
 * only gray [isOnHold], when something else has the phone's sound and the voice can't talk either.
 */
internal data class BubbleLook(
    val look: LiveLook,
    val isHermesWorking: Boolean,
    val isMuted: Boolean = false,
    val isOnHold: Boolean = false
) {
    val lit get() = look.lit && !isQuiet
    val isQuiet get() = isMuted || isOnHold
    val isSilent get() = isQuiet && look != LiveLook.TALKING
}

/** Beyond this many dp the window of a docked bubble would cut the drawing off. */
internal val BubbleLook?.reach get() = if (this == null) DOCK_REACH else LIVE_REACH
