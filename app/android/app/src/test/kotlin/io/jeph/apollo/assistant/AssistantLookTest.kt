package io.jeph.apollo.assistant

import io.flutter.plugin.common.MethodCall
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AssistantLookTest {
    @Test
    fun shouldUnderstandEveryLookOfALiveCall() {
        val looks = listOf("resting", "listening", "talking", "resultNext")
            .map { render(live = live(it, isMuted = false)).live }

        assertEquals(
            listOf(
                BubbleLook(LiveLook.RESTING, isHermesWorking = true),
                BubbleLook(LiveLook.LISTENING, isHermesWorking = true),
                BubbleLook(LiveLook.TALKING, isHermesWorking = true),
                BubbleLook(LiveLook.RESULT_NEXT, isHermesWorking = true)
            ),
            looks
        )
    }

    @Test
    fun shouldTalkWhileTheUserIsMuted() {
        assertEquals(
            BubbleLook(LiveLook.TALKING, isHermesWorking = true, isMuted = true),
            render(live = live("talking", isMuted = true)).live
        )
    }

    @Test
    fun shouldHaveNoLiveLookOutsideALiveCall() {
        assertNull(render(live = null).live)
    }

    @Test
    fun shouldEndACallOnlyWithTheFirstLookWithoutOne() {
        val inCall = render(live = live("listening", isMuted = false))
        val outsideCall = render(live = null)

        assertTrue(outsideCall.endsCallOf(inCall))
        assertFalse(inCall.endsCallOf(inCall))
        assertFalse(inCall.endsCallOf(outsideCall))
        assertFalse(outsideCall.endsCallOf(outsideCall))
        assertFalse(outsideCall.endsCallOf(null))
    }

    @Test
    fun shouldKeepAChatOnlyWhenThereIsOneAndItWasUsed() {
        assertEquals(
            listOf(true, false, false),
            listOf(
                render(title = "Lunch", keepsBubble = true),
                render(title = "Lunch", keepsBubble = false),
                render(title = null, keepsBubble = true)
            ).map { it.keepsChat }
        )
    }

    private fun live(look: String, isMuted: Boolean) = mapOf(
        "look" to look,
        "isHermesWorking" to true,
        "isMuted" to isMuted,
        "isOnHold" to false
    )

    private fun render(
        live: Map<String, Any>? = null,
        title: String? = null,
        keepsBubble: Boolean = false
    ) = MethodCall(
        "render",
        mapOf(
            "mood" to "resting",
            "appearance" to "auto",
            "coversNavigationBar" to false,
            "title" to title,
            "keepsBubble" to keepsBubble,
            "seat" to null,
            "live" to live,
            "offersChat" to true,
            "isChatOn" to false
        )
    ).assistantLook()
}
