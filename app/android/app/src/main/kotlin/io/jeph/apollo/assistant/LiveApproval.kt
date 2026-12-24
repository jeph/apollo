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
    val choices: List<ApprovalChoice>
)

internal fun Map<String, Any?>.liveApproval() = LiveApproval(
    id = getValue("id") as String,
    question = getValue("question") as String,
    command = visibleCommand(getValue("command") as String),
    reason = getValue("reason") as String?,
    deadline = getValue("deadline") as String?,
    error = getValue("error") as String?,
    isSubmitting = getValue("isSubmitting") as Boolean,
    choices = (getValue("choices") as List<*>).map { approvalChoice(it as Map<*, *>) }
)

private fun approvalChoice(choice: Map<*, *>) = ApprovalChoice(
    id = choice["id"] as String,
    label = choice["label"] as String,
    style = ChoiceStyle.valueOf((choice["style"] as String).uppercase(Locale.ROOT)),
    needsWholeCommand = choice["needsWholeCommand"] as Boolean
)

/** Characters that can't be seen could hide a part of the command or show it in another order. */
internal fun visibleCommand(command: String) = buildString {
    command.codePoints().forEach { point ->
        if (point == '\n'.code || point == '\t'.code || Character.getType(point) !in UNSEEN) {
            appendCodePoint(point)
        } else {
            append("<U+%04X>".format(Locale.ROOT, point))
        }
    }
}

private val UNSEEN = setOf(
    Character.CONTROL,
    Character.FORMAT,
    Character.LINE_SEPARATOR,
    Character.PARAGRAPH_SEPARATOR
).map(Byte::toInt)

/** Two short choices in a row share a line, as in the chat. */
internal fun List<ApprovalChoice>.lines(): List<List<ApprovalChoice>> {
    val lines = mutableListOf<List<ApprovalChoice>>()
    forEach { choice ->
        val previous = lines.lastOrNull()?.singleOrNull()
        if (choice.style == ChoiceStyle.SECONDARY && previous?.style == ChoiceStyle.SECONDARY) {
            lines[lines.lastIndex] = listOf(previous, choice)
        } else {
            lines += listOf(choice)
        }
    }
    return lines
}
