package io.jeph.apollo.assistant

/** [startsOver] when the bubble wasn't on the screen, so that no earlier chats come along. */
private data class Opening(val resume: Boolean, val startsOver: Boolean)

internal class AssistantOpenings(
    private val send: (method: String, arguments: Any?) -> Unit,
    private val lastChat: () -> String?
) {
    var open = false
        private set
    var heard = false
        private set
    private var missed: Opening? = null

    fun opened(resume: Boolean, startsOver: Boolean) {
        open = true
        announce(Opening(resume, startsOver || missed?.startsOver == true))
    }

    fun requestedInApp() = announce(Opening(resume = false, startsOver = false))

    fun closed() {
        open = false
        if (heard) send("closed", null) else missed = null
    }

    fun report(reply: (opening: Map<String, Any?>?) -> Unit) {
        val opening = missed
        missed = null
        heard = true
        if (open || opening == null) return reply(opening?.let(::arguments))
        reply(null)
        announce(opening)
    }

    private fun announce(opening: Opening) {
        if (heard) send("opened", arguments(opening)) else missed = opening
    }

    private fun arguments(opening: Opening) = mapOf(
        RESUME to opening.resume,
        "startsOver" to opening.startsOver,
        "open" to open,
        "chat" to if (opening.resume) lastChat() else null
    )
}
