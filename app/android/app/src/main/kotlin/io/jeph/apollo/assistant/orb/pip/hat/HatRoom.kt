package io.jeph.apollo.assistant.orb.pip.hat

import io.jeph.apollo.assistant.orb.pip.PIP_SIZE
import io.jeph.apollo.overlay.BUBBLE_RADIUS
import kotlin.math.ceil

/** How far a hat reaches to the side of a docked bubble's centre, in dp. */
internal val PipHat?.reach get() = this?.let { inDp(it.fit.side + ROOM_TO_SWING) } ?: 0

/** How far it reaches above that. */
internal val PipHat?.headroom get() = this?.let { inDp(it.fit.top + ROOM_TO_RISE) } ?: 0

private fun inDp(headRadii: Float) = ceil(headRadii * PIP_SIZE * BUBBLE_RADIUS).toInt()

/** From the centre of the bubble in dp, for the tallest hat while Pip tilts his head or rises. */
internal const val HAT_REACH = 70

// In dp from the centre of the bubble, for a hat that flies off or turns around with Pip.
internal const val HAT_CHANGE_REACH = 80
internal const val HAT_CHANGE_HEADROOM = 96

// Android lets no touch through the window of a docked bubble, so it has little room to spare.
// These are in radii of Pip's head.
private const val ROOM_TO_SWING = 0.15f
private const val ROOM_TO_RISE = 0.2f
