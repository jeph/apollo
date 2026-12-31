package io.jeph.apollo.pilot

import android.graphics.Canvas
import io.jeph.apollo.assistant.AssistantBubble
import io.jeph.apollo.assistant.orb.AssistantOrb

/** Pip's wand while he is at the edge of the screen. */
internal class BubbleMagic(
    private val bubble: AssistantBubble,
    private val orb: () -> AssistantOrb
) : Magic {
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
