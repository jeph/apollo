package io.jeph.apollo.control

private const val ANSWER_DELAY_MS = 500L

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

/** Refuses touches that began before the user could have read the question. */
internal class AnswerGuard {
    private var shownAt: Long? = null

    fun appearing() {
        shownAt = null
    }

    fun appeared(now: Long) {
        shownAt = now
    }

    fun accepts(touchBegan: Long, obscured: Boolean): Boolean {
        val shown = shownAt ?: return false
        return !obscured && touchBegan - shown >= ANSWER_DELAY_MS
    }
}
