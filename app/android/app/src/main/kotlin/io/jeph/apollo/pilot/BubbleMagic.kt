package io.jeph.apollo.pilot

import android.graphics.Canvas
import android.graphics.RectF
import io.jeph.apollo.assistant.AssistantBubble
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.pip.WAND_REACH

/** Pip's wand while he is at the edge of the screen. */
internal class BubbleMagic(
    private val bubble: AssistantBubble,
    private val orb: () -> AssistantOrb
) : Magic {
    /** Where the wand can be on the display while it is out. */
    val area: RectF?
        get() {
            val place = bubble.drawnAt.takeIf { bubble.window != null && orb().wand.isOut }
            val radius = (place ?: return null).diameter / 2
            val inward = WAND_REACH * radius * if (bubble.edge == OrbEdge.RIGHT) -1 else 1
            return RectF(
                minOf(place.centerX, place.centerX + inward),
                place.centerY - 2 * radius,
                maxOf(place.centerX, place.centerX + inward),
                place.centerY + 2 * radius
            )
        }

    override fun cast() {
        val window = bubble.window ?: return
        orb().wand.cast()
        window.invalidate()
    }

    override fun draw(canvas: Canvas): Boolean {
        val window = bubble.window ?: return false
        // Android takes a picture of the screen while the bubble is transparent.
        if (window.alpha > 0f) bubble.drawnAt?.let { orb().drawWand(canvas, it) }
        return orb().wand.isOut
    }
}
