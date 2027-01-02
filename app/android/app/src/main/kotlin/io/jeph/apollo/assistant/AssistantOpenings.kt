package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.OrbPlace

/** [startsOver] when the bubble wasn't on the screen, so that a new chat opens. */
private data class Opening(val resume: Boolean, val startsOver: Boolean)

internal class AssistantOpenings(
    private val send: (method: String, arguments: Any?) -> Unit,
    private val lastChat: () -> String?,
    private val dismissed: () -> Boolean
) {
    /** Over other apps. */
    var open = false
        private set

    /** Over the page that is open in Apollo. */
    var openInApp = false
        private set
    var heard = false
        private set
    private var missed: Opening? = null

    fun opened(resume: Boolean, startsOver: Boolean, inApp: Boolean = false) {
        open = !inApp
        openInApp = inApp
        announce(Opening(resume, startsOver || missed?.startsOver == true))
    }

    /** Android draws the [bubble] again. Dart keeps its own right there until it has given it back. */
    fun leaving(bubble: OrbPlace) {
        if (heard) send("leaving", bubble.toMap())
    }

    fun closed() {
        open = false
        openInApp = false
        if (heard) send("closed", null) else missed = null
    }

    /** Replies whether the assistant was dismissed before Dart heard anything, and how it opened. */
    fun report(reply: (missedDismissal: Boolean, opening: Map<String, Any?>?) -> Unit) {
        val missedDismissal = !heard && dismissed()
        val opening = missed
        missed = null
        heard = true
        reply(missedDismissal, opening?.let(::arguments))
    }

    private fun announce(opening: Opening) {
        if (heard) send("opened", arguments(opening)) else missed = opening
    }

    private fun arguments(opening: Opening) = mapOf(
        RESUME to opening.resume,
        "startsOver" to opening.startsOver,
        "isInApp" to openInApp,
        "chat" to if (opening.resume) lastChat() else null
    )
}
