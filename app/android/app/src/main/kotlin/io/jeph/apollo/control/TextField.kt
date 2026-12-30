package io.jeph.apollo.control

private const val UNREADABLE = "The text field can't be read."
private const val NOT_ARRIVED = "The field didn't take this text. Its value is in the list."
private const val NO_KEYBOARD =
    "The field doesn't take text this way and doesn't have the cursor, so nothing was typed."
private const val NOT_SUBMITTED = "The text is in the field, but it was not sent."

internal interface TextField {
    /** Returns null once the field is gone. */
    suspend fun content(): FieldContent?

    suspend fun focus()

    /** Whether a keyboard writes to this field, and not to one in a dialog above it. */
    suspend fun hasCursor(): Boolean

    suspend fun set(text: TypedText): Boolean

    /** Submits this field itself, wherever the cursor is. */
    suspend fun submit(): Boolean

    /** Returns null if nothing in the app of this field takes text from a keyboard now. */
    fun keyboard(): FieldKeyboard?

    suspend fun awaitText(isExpected: (String) -> Boolean): Boolean
}

internal suspend fun TextField.type(wanted: AndroidAction.TypeText, result: TypedText): Attempt {
    val before = content()
    focus()
    val problem = when {
        before == null -> UNREADABLE
        else -> fill(before, wanted, result) ?: NOT_SUBMITTED.takeIf { wanted.submit && !send() }
    }
    return problem?.let(Attempt::Refused) ?: Attempt.Done
}

internal suspend fun TextField.send(): Boolean = submit() || keyboardHere()?.send() != null

private suspend fun TextField.fill(
    before: FieldContent,
    wanted: AndroidAction.TypeText,
    result: TypedText
): String? {
    if (set(result) && awaitText(result::hasArrivedIn)) return null
    val isUntouched = content()?.text == before.text
    val keyboard = if (isUntouched) keyboardHere() else null
    keyboard?.enter(wanted.text, before.text.length.takeIf { wanted.replace })
    return when {
        isUntouched && keyboard == null -> NO_KEYBOARD
        keyboard == null || !awaitText(result::hasArrivedIn) -> NOT_ARRIVED
        else -> null
    }
}

/** Use it at once, since the user or the app can move the cursor at any time. */
private suspend fun TextField.keyboardHere(): FieldKeyboard? =
    if (hasCursor()) keyboard()?.takeUnless { it.isForPassword } else null
