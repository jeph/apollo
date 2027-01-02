package io.jeph.apollo.assistant

import java.util.Locale

internal enum class ChoiceStyle { PRIMARY, SECONDARY, DANGER }

internal data class ApprovalChoice(
    val id: String,
    val label: String,
    val style: ChoiceStyle,
    /** Only for someone who can read all of the command. */
    val needsWholeCommand: Boolean
)

/** A command that waits for the user's OK, in the words of Dart. */
internal data class LiveApproval(
    val id: String,
    val question: String,
    val command: String,
    val reason: String?,
    val deadline: String?,
    val error: String?,
    val isSubmitting: Boolean,
    val tooLong: String,
    val openChat: String,
    val lines: List<List<ApprovalChoice>>
)

internal fun Map<String, Any?>.liveApproval() = LiveApproval(
    id = getValue("id") as String,
    question = getValue("question") as String,
    command = getValue("command") as String,
    reason = getValue("reason") as String?,
    deadline = getValue("deadline") as String?,
    error = getValue("error") as String?,
    isSubmitting = getValue("isSubmitting") as Boolean,
    tooLong = getValue("tooLong") as String,
    openChat = getValue("openChat") as String,
    lines = (getValue("lines") as List<*>).map { line ->
        (line as List<*>).map { approvalChoice(it as Map<*, *>) }
    }
)

private fun approvalChoice(choice: Map<*, *>) = ApprovalChoice(
    id = choice["id"] as String,
    label = choice["label"] as String,
    style = ChoiceStyle.valueOf((choice["style"] as String).uppercase(Locale.ROOT)),
    needsWholeCommand = choice["needsWholeCommand"] as Boolean
)
