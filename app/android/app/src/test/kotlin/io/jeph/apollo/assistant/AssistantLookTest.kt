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
        val looks = listOf("resting", "listening", "talking", "resultNext", "muted")
            .map { render(live = mapOf("look" to it, "isHermesWorking" to true)).live }

        assertEquals(
            listOf(
                BubbleLook(LiveLook.RESTING, isHermesWorking = true),
                BubbleLook(LiveLook.LISTENING, isHermesWorking = true),
                BubbleLook(LiveLook.TALKING, isHermesWorking = true),
                BubbleLook(LiveLook.RESULT_NEXT, isHermesWorking = true),
                BubbleLook(LiveLook.MUTED, isHermesWorking = true)
            ),
            looks
        )
    }

    @Test
    fun shouldHaveNoLiveLookOutsideALiveCall() {
        assertNull(render(live = null).live)
    }

    @Test
    fun shouldEndACallOnlyWithTheFirstLookWithoutOne() {
        val inCall = render(live = mapOf("look" to "listening", "isHermesWorking" to false))
        val outsideCall = render(live = null)

        assertTrue(outsideCall.endsCallOf(inCall))
        assertFalse(inCall.endsCallOf(inCall))
        assertFalse(inCall.endsCallOf(outsideCall))
        assertFalse(outsideCall.endsCallOf(outsideCall))
        assertFalse(outsideCall.endsCallOf(null))
    }

    private fun render(live: Map<String, Any>?) = MethodCall(
        "render",
        mapOf(
            "mood" to "resting",
            "appearance" to "auto",
            "coversNavigationBar" to false,
            "title" to null,
            "seat" to null,
            "live" to live
        )
    ).assistantLook()
}
