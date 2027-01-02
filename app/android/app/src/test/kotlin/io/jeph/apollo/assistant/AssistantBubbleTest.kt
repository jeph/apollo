package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.OrbMood
import org.junit.Assert.assertEquals
import org.junit.Test

class AssistantBubbleTest {
    @Test
    fun shouldNameTheLastChatUnlessTheNewsMayBeFromAnother() {
        assertEquals(
            "Lunch, working",
            bubbleDescription("Jarvis", "Lunch", OrbMood.WORKING, needsAnswer = false)
        )
        assertEquals(
            "Jarvis, something new",
            bubbleDescription("Jarvis", "Lunch", OrbMood.UNREAD, needsAnswer = false)
        )
        assertEquals(
            "Jarvis, needs your answer",
            bubbleDescription("Jarvis", "Lunch", OrbMood.UNREAD, needsAnswer = true)
        )
        assertEquals(
            "Jarvis, something new, still working",
            bubbleDescription("Jarvis", "Lunch", OrbMood.WORKING_UNREAD, needsAnswer = false)
        )
        assertEquals(
            "Jarvis, needs your answer, still working",
            bubbleDescription("Jarvis", "Lunch", OrbMood.WORKING_UNREAD, needsAnswer = true)
        )
        assertEquals(
            "Lunch",
            bubbleDescription("Jarvis", "Lunch", OrbMood.RESTING, needsAnswer = false)
        )
        assertEquals(
            "Jarvis",
            bubbleDescription("Jarvis", null, OrbMood.RESTING, needsAnswer = false)
        )
    }
}
