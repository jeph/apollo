package io.jeph.apollo.control

import java.text.BreakIterator

private const val MAX_TEXT_LENGTH = 1000
private const val MAX_ACTION_LENGTH = 60
private const val ZERO_WIDTH_NON_JOINER = '\u200c'
private const val ZERO_WIDTH_JOINER = '\u200d'
private const val OBJECT_PLACEHOLDER = 0xfffc

internal fun cleaned(raw: CharSequence?, limit: Int = MAX_TEXT_LENGTH): String? {
    if (raw == null) return null
    val text = buildString {
        raw.codePoints().forEach { character ->
            when {
                isSpace(character) -> if (!endsWith(' ')) append(' ')
                isReadable(character) -> appendCodePoint(character)
            }
        }
    }
    return text.trim(' ', ZERO_WIDTH_JOINER, ZERO_WIDTH_NON_JOINER)
        .ifEmpty { null }
        ?.shortened(limit)
}

internal fun cleanedActionName(raw: String?): String? =
    cleaned(raw?.replace(',', ' ')?.replace('"', '\''), MAX_ACTION_LENGTH)

internal fun quoted(text: String): String =
    "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"") + "\""

internal fun String.mentions(phrase: String): Boolean =
    generateSequence(indexOf(phrase, ignoreCase = true)) { start ->
        indexOf(phrase, start + 1, ignoreCase = true)
    }
        .takeWhile { it >= 0 }
        .any { start -> isWordEdge(start) && isWordEdge(start + phrase.length) }

private fun String.isWordEdge(index: Int): Boolean =
    index == 0 || index == length || !this[index - 1].isLetterOrDigit() ||
        !this[index].isLetterOrDigit()

private fun String.shortened(limit: Int): String {
    if (length <= limit) return this
    val characters = BreakIterator.getCharacterInstance()
    characters.setText(this)
    return take(characters.preceding(limit)).trimEnd() + "…"
}

private fun isSpace(character: Int) = Character.isWhitespace(character) ||
    Character.isSpaceChar(character) ||
    character == '\u0085'.code

private fun isReadable(character: Int): Boolean = when (Character.getType(character).toByte()) {
    Character.CONTROL, Character.PRIVATE_USE, Character.SURROGATE, Character.UNASSIGNED -> false

    Character.FORMAT ->
        character == ZERO_WIDTH_JOINER.code || character == ZERO_WIDTH_NON_JOINER.code

    else -> character != OBJECT_PLACEHOLDER
}
