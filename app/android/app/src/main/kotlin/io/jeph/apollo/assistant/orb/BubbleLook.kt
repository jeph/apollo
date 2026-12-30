package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.DOCK_REACH

/** How far a Live bubble's glow reaches from its centre, in dp. */
internal const val LIVE_REACH = 50

/** The bubble is [lit] while the call hears the user, who may be muted. */
internal enum class LiveLook(val lit: Boolean = true) {
    RESTING(lit = false),
    LISTENING,
    TALKING,
    RESULT_NEXT
}

/**
 * What the bubble shows during a Live call. It is only gray [isOnHold], when something else has the
 * device's sound and the voice can't talk either.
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
