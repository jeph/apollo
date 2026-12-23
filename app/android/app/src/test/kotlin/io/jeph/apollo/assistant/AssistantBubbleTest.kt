package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.OrbMood
import org.junit.Assert.assertEquals
import org.junit.Test

class AssistantBubbleTest {
    @Test
    fun shouldNameTheChatAndOnlyTheMoodsWorthReturningFor() {
        assertEquals("Lunch, working", bubbleDescription("Lunch", OrbMood.WORKING))
        assertEquals("Lunch, new reply", bubbleDescription("Lunch", OrbMood.UNREAD))
        assertEquals("Lunch", bubbleDescription("Lunch", OrbMood.RESTING))
    }
}
