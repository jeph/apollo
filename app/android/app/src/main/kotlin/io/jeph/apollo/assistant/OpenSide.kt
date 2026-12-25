package io.jeph.apollo.assistant

internal enum class SideContent { BUTTONS, PROBLEM, QUESTION }

/** Decides what is beside the bubble in a Live call. */
internal class OpenSide {
    private var sharing: SharingLook? = null
    private var question: String? = null
    private var raised: SideContent? = null

    fun toggleButtons() {
        raised = SideContent.BUTTONS.takeIf { raised != it }
    }

    fun close() {
        raised = null
    }

    /**
     * A new question of Hermes closes everything else. The buttons can still be opened over it, but
     * a problem waits until it is answered.
     */
    fun follow(sharing: SharingLook?, question: String?): SideContent? {
        if (question != null && question != this.question) close()
        this.question = question
        if (question == null && sharing != this.sharing) {
            this.sharing = sharing
            if (sharing?.problem != null) {
                raised = SideContent.PROBLEM
            } else if (raised == SideContent.PROBLEM) {
                close()
            }
        }
        return raised ?: SideContent.QUESTION.takeIf { question != null }
    }
}
