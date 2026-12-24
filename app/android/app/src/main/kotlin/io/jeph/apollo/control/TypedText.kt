package io.jeph.apollo.control

/** [start] and [end] of the selection come in any order, and may be anything if there is none. */
internal data class FieldContent(
    val text: String,
    val start: Int,
    val end: Int,
    val isFocused: Boolean
)

internal data class TypedText(val text: String, val cursor: Int)

internal val ScreenNode.fieldContent
    get() = FieldContent(
        text = if (isShowingHint) "" else text.orEmpty(),
        start = selectionStart,
        end = selectionEnd,
        isFocused = isFocused
    )

internal fun FieldContent.typing(typed: String, replace: Boolean): TypedText {
    if (replace) return TypedText(typed, typed.length)
    val (from, to) = selection()
    val before = text.take(from) + typed
    return TypedText(before + text.drop(to), before.length)
}

/** Without focus, a field's cursor is not where the user would expect the text to go. */
private fun FieldContent.selection(): Pair<Int, Int> {
    val positions = 0..text.length
    if (!isFocused || start !in positions || end !in positions) {
        return text.length to text.length
    }
    val from = minOf(start, end).let { if (text.splitsPair(it)) it - 1 else it }
    val to = maxOf(start, end).let { if (text.splitsPair(it)) it + 1 else it }
    return if (start == end) from to from else from to to
}

private fun String.splitsPair(index: Int): Boolean =
    index in 1 until length && this[index - 1].isHighSurrogate() && this[index].isLowSurrogate()

/** Fields may format what is typed, such as a phone number. */
internal fun TypedText.hasArrivedIn(shown: String): Boolean {
    val expected = essence(text)
    return if (expected.isEmpty()) shown.trim() == text.trim() else essence(shown) == expected
}

private fun essence(text: String): String = text.filter { it.isLetterOrDigit() }.lowercase()
