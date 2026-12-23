package io.jeph.apollo.assistant

internal class AssistantOpenings(private val send: (method: String, arguments: Any?) -> Unit) {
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

    fun report(reply: (resume: Boolean?) -> Unit) {
        val resume = missed
        missed = null
        heard = true
        if (open || resume == null) return reply(resume)
        reply(null)
        announce(resume)
    }

    private fun announce(resume: Boolean) {
        if (heard) send("opened", mapOf("resume" to resume, "open" to open)) else missed = resume
    }
}
