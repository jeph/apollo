package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Test

class LiveApprovalTest {
    @Test
    fun shouldPutTwoSecondaryChoicesInOneLineAsInTheChat() {
        val once = choice("once", ChoiceStyle.PRIMARY)
        val session = choice("session", ChoiceStyle.SECONDARY)
        val always = choice("always", ChoiceStyle.SECONDARY)
        val deny = choice("deny", ChoiceStyle.DANGER)

        assertEquals(
            listOf(listOf(once), listOf(session, always), listOf(deny)),
            listOf(once, session, always, deny).lines()
        )
        assertEquals(
            listOf(listOf(once), listOf(session), listOf(deny)),
            listOf(once, session, deny).lines()
        )
    }

    @Test
    fun shouldShowCharactersThatHideOrReorderACommand() {
        assertEquals("cat <U+202E>txt.exe<U+200B>", visibleCommand("cat \u202Etxt.exe\u200B"))
        assertEquals("ls<U+000D>\nrm\t-r 'שלום' 🚋", visibleCommand("ls\r\nrm\t-r 'שלום' 🚋"))
    }

    private fun choice(id: String, style: ChoiceStyle) =
        ApprovalChoice(id, label = id, style, needsWholeCommand = false)
}
