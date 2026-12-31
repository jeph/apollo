package io.jeph.apollo.assistant

import android.os.Handler
import android.os.Looper
import io.jeph.apollo.assistant.orb.MILLIS_PER_SECOND
import io.jeph.apollo.assistant.orb.pip.PipPop
import io.jeph.apollo.assistant.orb.pip.PopMove
import io.jeph.apollo.overlay.DockedBubble
import io.jeph.apollo.timing.schedule

/** Lets Pip pop up at the edge of the screen, and pop away before his window goes. */
internal class BubblePop(private val pip: () -> PipPop, private val onGone: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private var cancelEnd = {}
    val isLeaving get() = pip().isLeaving

    /** Goes before the [bubble] is shown or hidden, because a call started or ended. */
    fun prepare(bubble: DockedBubble, belongsHere: Boolean) {
        if (!bubble.isAnimated || bubble.dragged) return
        val isHere = bubble.isAttachedToWindow
        when {
            belongsHere && !isHere -> arrive()

            isHere && !belongsHere -> {
                leave()
                // Gives its window the room for the move.
                bubble.show()
            }
        }
    }

    /** Something keeps him after all. */
    fun stay() {
        if (isLeaving) arrive()
    }

    private fun arrive() {
        cancelEnd()
        pip().start(PopMove.IN)
    }

    /** Doesn't wait for its last frame, which never comes if the screen turns off meanwhile. */
    private fun leave() {
        cancelEnd()
        pip().start(PopMove.OUT)
        cancelEnd = main.schedule((PopMove.OUT.seconds * MILLIS_PER_SECOND).toLong()) {
            if (!isLeaving) return@schedule
            pip().stop()
            onGone()
        }
    }
}
