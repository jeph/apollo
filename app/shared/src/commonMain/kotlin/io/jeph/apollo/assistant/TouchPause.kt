package io.jeph.apollo.assistant

const val TOUCH_PAUSE_MS = 1_000L

/** Someone who was tapping the app below when a question appeared didn't mean to answer it. */
class TouchPause(private val lengthMs: Long) {
    private var over = 0L

    fun start(now: Long) {
        over = now + lengthMs
    }

    fun isOver(pressed: Long) = pressed >= over
}
