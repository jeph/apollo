package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Test

class LiveApprovalTest {
    @Test
    fun shouldTakeTheLinesOfChoicesAsDartSendsThem() {
        val approval = mapOf(
            "id" to "prompt-7",
            "question" to "Run this command?",
            "command" to "rm -rf /volume1/old",
            "reason" to null,
            "deadline" to null,
            "error" to null,
            "isSubmitting" to false,
            "tooLong" to "Not everything fits here.",
            "openChat" to "Open chat",
            "lines" to listOf(
                listOf(choice("session", "secondary"), choice("always", "secondary")),
                listOf(choice("deny", "danger", needsWholeCommand = false))
            )
        ).liveApproval()

        assertEquals(
            listOf(
                listOf(
                    ApprovalChoice("session", "session", ChoiceStyle.SECONDARY, true),
                    ApprovalChoice("always", "always", ChoiceStyle.SECONDARY, true)
                ),
                listOf(ApprovalChoice("deny", "deny", ChoiceStyle.DANGER, false))
            ),
            approval.lines
        )
    }

    private fun choice(id: String, style: String, needsWholeCommand: Boolean = true) =
        mapOf("id" to id, "label" to id, "style" to style, "needsWholeCommand" to needsWholeCommand)
}
