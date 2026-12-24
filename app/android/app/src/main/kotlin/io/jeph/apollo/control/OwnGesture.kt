package io.jeph.apollo.control

// Android dates the touch that a click stands for a few milliseconds after the click is done.
private const val LATE_CLICK_MS = 500L

/** Knows which touches Apollo made itself. Times are those of the touch, which may arrive late. */
internal class OwnGesture(private val now: () -> Long) {
    private var startedAt: Long? = null
    private var endedAt: Long? = null

    fun started() {
        startedAt = now()
        endedAt = null
    }

    fun ended() {
        endedAt = now()
    }

    fun made(touchTime: Long): Boolean {
        val start = startedAt ?: return false
        return touchTime in start..(endedAt?.plus(LATE_CLICK_MS) ?: Long.MAX_VALUE)
    }
}
