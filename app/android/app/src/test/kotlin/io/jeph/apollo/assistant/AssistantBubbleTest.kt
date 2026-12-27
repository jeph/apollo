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
            "Lunch",
            bubbleDescription("Jarvis", "Lunch", OrbMood.RESTING, needsAnswer = false)
        )
        assertEquals(
            "Jarvis",
            bubbleDescription("Jarvis", null, OrbMood.RESTING, needsAnswer = false)
        )
    }

    @Test
    fun shouldSayWhetherALiveCallIsMutedAndHermesIsWorking() {
        assertEquals(
            "Jarvis Live, listening",
            liveDescription(
                "Jarvis",
                BubbleLook(LiveLook.LISTENING, isHermesWorking = false),
                sharing = null
            )
        )
        assertEquals(
            "Jarvis Live, muted, Hermes is working",
            liveDescription(
                "Jarvis",
                BubbleLook(LiveLook.RESTING, isHermesWorking = true, isMuted = true),
                sharing = null
            )
        )
    }

    @Test
    fun shouldSayThatTheCallIsOnHold() {
        assertEquals(
            "Jarvis Live, on hold",
            liveDescription(
                "Jarvis",
                BubbleLook(LiveLook.RESTING, isHermesWorking = false, isOnHold = true),
                sharing = null
            )
        )
    }

    @Test
    fun shouldSayWhetherTheVoiceSeesTheScreen() {
        val muted = BubbleLook(LiveLook.RESTING, isHermesWorking = false, isMuted = true)

        assertEquals(
            "Jarvis Live, muted, sees your screen",
            liveDescription("Jarvis", muted, SharingLook(SharingState.ON))
        )
        assertEquals(
            "Jarvis Live, muted",
            liveDescription("Jarvis", muted, SharingLook(SharingState.ASKING))
        )
    }
}
