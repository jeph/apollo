package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import io.jeph.apollo.assistant.orb.pip.PIP_SIZE
import io.jeph.apollo.assistant.orb.pip.PipFigure
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.overlay.BUBBLE_RADIUS
import kotlin.math.ceil

/** What the user chose for the assistant's bubble. Only Pip wears the [hat]. */
internal data class BubbleOutfit(val style: BubbleStyle, val hat: PipHat? = null) {
    private val worn get() = hat?.takeIf { style == BubbleStyle.PIP }?.fit

    /** How far a hat reaches to the side of a docked bubble's centre, in dp. */
    val reach get() = worn?.let { inDp(it.side + ROOM_TO_SWING) } ?: 0

    /** How far it reaches above that. */
    val headroom get() = worn?.let { inDp(it.top + ROOM_TO_RISE) } ?: 0

    private fun inDp(headRadii: Float) = ceil(headRadii * PIP_SIZE * BUBBLE_RADIUS).toInt()

    fun figure(resources: Resources): BubbleFigure = when (style) {
        BubbleStyle.CLASSIC -> ClassicFigure(resources)
        BubbleStyle.PIP -> PipFigure(resources, hat)
    }
}

/** From the centre of the bubble in dp, for the tallest hat while Pip tilts his head or rises. */
internal const val HAT_REACH = 70

// In dp from the centre of the bubble, for a hat that flies off or turns around with Pip.
internal const val HAT_CHANGE_REACH = 80
internal const val HAT_CHANGE_HEADROOM = 96

// Android lets no touch through the window of a docked bubble, so it has little room to spare.
// These are in radii of Pip's head.
private const val ROOM_TO_SWING = 0.15f
private const val ROOM_TO_RISE = 0.2f
