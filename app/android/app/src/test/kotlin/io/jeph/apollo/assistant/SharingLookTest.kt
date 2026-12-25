package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SharingLookTest {
    @Test
    fun shouldOfferAnotherTryOnlyWhereThatCanHelp() {
        val lost = sharing(problem = "Couldn’t share. Try again", canRetry = true)
        val old = sharing(problem = "Sharing needs a newer Hermes", canRetry = false)

        assertEquals("Couldn’t share. Try again", lost.problem?.offer()?.label)
        assertEquals(BubbleGesture.SHARE_SCREEN, lost.problem?.offer()?.gesture)
        assertEquals("Sharing needs a newer Hermes", old.problem?.offer()?.label)
        assertNull(old.problem?.offer()?.gesture)
    }

    private fun sharing(problem: String, canRetry: Boolean) =
        mapOf("state" to "off", "problem" to problem, "canRetry" to canRetry).sharingLook()
}
