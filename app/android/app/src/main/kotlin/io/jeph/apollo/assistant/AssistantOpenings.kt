package io.jeph.apollo.assistant

internal class AssistantOpenings(
    private val send: (method: String, arguments: Any?) -> Unit,
    private val lastChat: () -> String?
) {
    var open = false
        private set
    var heard = false
        private set
    private var missed: Boolean? = null

    fun opened(resume: Boolean) {
        open = true
        announce(resume)
    }

    fun requestedInApp() = announce(resume = false)

    fun closed() {
        open = false
        if (heard) send("closed", null) else missed = null
    }

    fun report(reply: (opening: Map<String, Any?>?) -> Unit) {
        val resume = missed
        missed = null
        heard = true
        if (open || resume == null) return reply(resume?.let(::opening))
        reply(null)
        announce(resume)
    }

    private fun announce(resume: Boolean) {
        if (heard) send("opened", opening(resume)) else missed = resume
    }

    private fun opening(resume: Boolean) = mapOf(
        RESUME to resume,
        "open" to open,
        "chat" to if (resume) lastChat() else null
    )
}
