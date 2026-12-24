package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

private const val SMILE = "😀"

class TypedTextTest {
    private fun field(text: String, start: Int, end: Int = start, isFocused: Boolean = true) =
        FieldContent(text, start, end, isFocused)

    @Test
    fun shouldPutTextWhereTheCursorIs() {
        assertEquals(TypedText("ab-cd", cursor = 3), field("abcd", 2).typing("-", false))
    }

    @Test
    fun shouldReplaceASelectionMadeInEitherDirection() {
        val expected = TypedText("a-d", cursor = 2)

        assertEquals(
            listOf(expected, expected),
            listOf(field("abcd", 1, 3), field("abcd", 3, 1)).map { it.typing("-", false) }
        )
    }

    @Test
    fun shouldAppendWhereNoCursorIsKnown() {
        val expected = TypedText("abcd-", cursor = 5)

        assertEquals(
            List(3) { expected },
            listOf(
                field("abcd", -1),
                field("abcd", 1, 9),
                field("abcd", 0, isFocused = false)
            ).map { it.typing("-", false) }
        )
    }

    @Test
    fun shouldReplaceEverythingWhenAsked() {
        assertEquals(TypedText("new", cursor = 3), field("old text", 2).typing("new", true))
    }

    @Test
    fun shouldNeverCutACharacterInHalf() {
        assertEquals(
            listOf(
                TypedText("a-${SMILE}b", cursor = 2),
                TypedText("a-b", cursor = 2)
            ),
            listOf(
                field("a${SMILE}b", 2),
                field("a${SMILE}b", 2, 3)
            ).map { it.typing("-", false) }
        )
    }

    @Test
    fun shouldRecognizeTextThatTheFieldFormatted() {
        val number = TypedText("5551234567", cursor = 10)
        val smile = TypedText(SMILE, cursor = 2)

        assertEquals(
            listOf(true, false, true, false),
            listOf(
                number.hasArrivedIn("(555) 123-4567"),
                number.hasArrivedIn("(555) 123"),
                smile.hasArrivedIn(SMILE),
                smile.hasArrivedIn("")
            )
        )
    }
}
