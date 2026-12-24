package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.OrbMood
import org.junit.Assert.assertEquals
import org.junit.Test

class AssistantBubbleTest {
    @Test
    fun shouldNameTheLastChatUnlessTheNewsMayBeFromAnother() {
        assertEquals("Lunch, working", bubbleDescription("Lunch", OrbMood.WORKING))
        assertEquals("Apollo, new reply", bubbleDescription("Lunch", OrbMood.UNREAD))
        assertEquals("Lunch", bubbleDescription("Lunch", OrbMood.RESTING))
        assertEquals("Apollo", bubbleDescription(null, OrbMood.RESTING))
    }
}
