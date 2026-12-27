package io.jeph.apollo.assistant

internal enum class SideContent { BUTTONS, QUESTION }

/** Decides what is beside the bubble in a Live call. */
internal class OpenSide {
    private var question: String? = null
    private var showsButtons = false

    fun toggleButtons() {
        showsButtons = !showsButtons
    }

    fun close() {
        showsButtons = false
    }

    /** A new question of Hermes closes the buttons. They can still be opened over it. */
    fun follow(question: String?): SideContent? {
        if (question != null && question != this.question) close()
        this.question = question
        return when {
            showsButtons -> SideContent.BUTTONS
            question != null -> SideContent.QUESTION
            else -> null
        }
    }
}
