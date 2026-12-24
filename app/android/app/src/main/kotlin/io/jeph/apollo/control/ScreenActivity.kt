package io.jeph.apollo.control

import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.withTimeoutOrNull

/** What the screen has been doing since the latest action. */
internal class ScreenActivity {
    private val changes = Channel<Unit>(Channel.CONFLATED)
    var scrolled = false
        private set

    fun forget() {
        scrolled = false
        val _ = changes.tryReceive()
    }

    fun changed() {
        val _ = changes.trySend(Unit)
    }

    fun scrolled() {
        scrolled = true
        changed()
    }

    suspend fun settle(pace: Pace) {
        val _ = withTimeoutOrNull(pace.longestMs) {
            do {
                val change = withTimeoutOrNull(pace.quietMs) { changes.receive() }
            } while (change != null)
        }
    }
}
