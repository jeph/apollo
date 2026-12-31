package io.jeph.apollo.pilot

import android.graphics.Rect
import android.view.View
import io.jeph.apollo.assistant.AssistantHost
import io.jeph.apollo.assistant.LATCHING_FRAMES
import io.jeph.apollo.assistant.afterFrames
import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.overlay.DockedBubble
import io.jeph.apollo.overlay.boundsOnScreen
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine

/** Apollo's own windows beside Pilot's. */
internal interface ApolloWindows {
    val isSheetOpen: Boolean
    val bubbles: List<Rect>
    val magic: Magic

    /** Bubbles don't get the [touch] that begins at [at]. What the user has opened does. */
    suspend fun during(at: ScreenPoint, touch: suspend () -> Miss?): Miss?
}

internal class FloatingWindows(private val assistant: AssistantHost) : ApolloWindows {
    private val windows get() = assistant.floatingBubbles
    override val magic: Magic = BubbleMagic(assistant.bubble) { assistant.orb }
    override val isSheetOpen get() = assistant.openSheet != null
    override val bubbles get() = windows.map { it.boundsOnScreen }

    override suspend fun during(at: ScreenPoint, touch: suspend () -> Miss?): Miss? {
        val covering = windows.filter { it.boundsOnScreen.contains(at.x, at.y) }
        val passing = covering.filterIsInstance<DockedBubble>().filterNot { it.dragged }
        return when {
            covering.isEmpty() -> touch()
            passing.size < covering.size -> Miss.BLOCKED
            else -> passing.lettingPass(touch)
        }
    }
}

private suspend fun List<DockedBubble>.lettingPass(touch: suspend () -> Miss?): Miss? = try {
    forEach { it.letsTouchesPass = true }
    forEach { it.awaitShown() }
    touch()
} finally {
    forEach { it.letsTouchesPass = false }
}

private suspend fun View.awaitShown() = suspendCancellableCoroutine { waiting ->
    afterFrames(LATCHING_FRAMES) { waiting.resume(Unit) }
}
