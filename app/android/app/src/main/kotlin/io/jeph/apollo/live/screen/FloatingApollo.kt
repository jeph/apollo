package io.jeph.apollo.live.screen

import android.os.Build
import android.os.SystemClock
import androidx.annotation.RequiresApi
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.DockedBubble
import io.jeph.apollo.overlay.boundsOnScreen

/** The last frame can still show the bubble on its way to where it now is. */
private const val ARRIVED_AFTER_MS = 500L

@RequiresApi(Build.VERSION_CODES.S)
internal class FloatingApollo(private val app: ApolloApplication) : OwnWindows {
    private var draggedAt = -ARRIVED_AFTER_MS
    override val areas
        get() = app.assistant.floatingBubbles.map { it.boundsOnScreen } +
            listOfNotNull(app.control.overlayBounds)

    override val areMoving: Boolean
        get() {
            val now = SystemClock.uptimeMillis()
            val isDragged = app.assistant.floatingBubbles.any { it is DockedBubble && it.dragged }
            if (isDragged) draggedAt = now
            return now - draggedAt < ARRIVED_AFTER_MS
        }
}
