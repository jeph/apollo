package io.jeph.apollo.live.screen

import android.os.SystemClock
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.DockedBubble
import io.jeph.apollo.overlay.boundsOnScreen

/** The last frame can still show the bubble on its way to where it now is. */
private const val ARRIVED_AFTER_MS = 500L

internal class FloatingApollo(private val app: ApolloApplication) : OwnWindows {
    private var draggedAt = -ARRIVED_AFTER_MS

    override fun now(): OwnAreas {
        val now = SystemClock.uptimeMillis()
        val bubbles = app.assistant.floatingBubbles
        if (bubbles.any { it is DockedBubble && it.dragged }) draggedAt = now
        return OwnAreas(
            bubbles.map { it.boundsOnScreen } + listOfNotNull(app.control.overlayBounds),
            areMoving = now - draggedAt < ARRIVED_AFTER_MS
        )
    }
}
