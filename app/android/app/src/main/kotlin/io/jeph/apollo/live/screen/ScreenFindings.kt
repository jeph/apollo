package io.jeph.apollo.live.screen

/**
 * Passes on what the capture thread finds. It can still be busy when the share ends, so nothing
 * gets through after that, and every open question is answered then. Main thread only.
 */
internal class ScreenFindings(private val onEvent: (ScreenEvent) -> Unit) {
    private class Question(val onLook: (ScreenLook?) -> Unit)

    private val open = mutableListOf<Question>()
    private var isClosed = false

    fun tell(event: ScreenEvent) {
        if (!isClosed) onEvent(event)
    }

    /** Returns how to answer [onLook], which only the first answer reaches. */
    fun ask(onLook: (ScreenLook?) -> Unit): (ScreenLook?) -> Unit {
        val question = Question(onLook)
        open += question
        return { look -> if (open.remove(question)) onLook(look) }
    }

    fun close() {
        isClosed = true
        val unanswered = open.toList()
        open.clear()
        unanswered.forEach { it.onLook(null) }
    }
}
