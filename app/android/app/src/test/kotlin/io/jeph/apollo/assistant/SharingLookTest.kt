package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SharingLookTest {
    @Test
    fun shouldOfferAnotherTryOnlyWhereThatCanHelp() {
        val lost = sharing(problem = "Couldn’t share. Try again", canRetry = true)
        val old = sharing(problem = "Sharing needs a newer Hermes", canRetry = false)

        assertEquals("Couldn’t share. Try again", lost.problem?.button()?.label)
        assertEquals(BubbleGesture.SHARE_SCREEN, lost.problem?.button()?.gesture)
        assertEquals("Sharing needs a newer Hermes", old.problem?.button()?.label)
        assertNull(old.problem?.button()?.gesture)
    }

    private fun sharing(problem: String, canRetry: Boolean) =
        mapOf("state" to "off", "problem" to problem, "canRetry" to canRetry).sharingLook()
}
