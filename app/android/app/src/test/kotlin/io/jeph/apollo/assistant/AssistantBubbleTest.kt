package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbMood
import org.junit.Assert.assertEquals
import org.junit.Test

class AssistantBubbleTest {
    @Test
    fun shouldNameTheLastChatUnlessTheNewsMayBeFromAnother() {
        assertEquals(
            "Lunch, working",
            bubbleDescription("Lunch", OrbMood.WORKING, needsAnswer = false)
        )
        assertEquals(
            "Apollo, something new",
            bubbleDescription("Lunch", OrbMood.UNREAD, needsAnswer = false)
        )
        assertEquals(
            "Apollo, needs your answer",
            bubbleDescription("Lunch", OrbMood.UNREAD, needsAnswer = true)
        )
        assertEquals(
            "Lunch",
            bubbleDescription("Lunch", OrbMood.RESTING, needsAnswer = false)
        )
        assertEquals("Apollo", bubbleDescription(null, OrbMood.RESTING, needsAnswer = false))
    }

    @Test
    fun shouldSayWhetherALiveCallIsMutedAndHermesIsWorking() {
        assertEquals(
            "Apollo Live, listening",
            liveDescription(BubbleLook(LiveLook.LISTENING, isHermesWorking = false))
        )
        assertEquals(
            "Apollo Live, muted, Hermes is working",
            liveDescription(BubbleLook(LiveLook.MUTED, isHermesWorking = true))
        )
    }

    @Test
    fun shouldSayWhetherTheVoiceSeesTheScreen() {
        val muted = BubbleLook(LiveLook.MUTED, isHermesWorking = false)

        assertEquals(
            "Apollo Live, muted, sees your screen",
            liveDescription(muted, SharingLook(SharingState.ON))
        )
        assertEquals(
            "Apollo Live, muted",
            liveDescription(muted, SharingLook(SharingState.ASKING))
        )
    }
}
