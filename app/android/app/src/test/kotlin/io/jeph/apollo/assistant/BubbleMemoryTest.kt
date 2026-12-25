package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BubbleMemoryTest {
    private val news = mapOf(
        "news.lunch" to "1700000000000:7",
        "news.travel" to "1700000900000:0",
        "last" to "plants"
    )

    @Test
    fun shouldOpenTheChatWithTheNewestNewsBeforeTheLastOne() {
        val memory = BubbleMemory(news)

        assertEquals(true to "travel", memory.hasNews to memory.chat(working = false))
    }

    @Test
    fun shouldOpenTheLastChatWhenNothingIsNew() {
        val memory = BubbleMemory(mapOf("last" to "plants"))

        assertEquals(false to "plants", memory.hasNews to memory.chat(working = false))
    }

    @Test
    fun shouldHaveNoChatToOpenBeforeTheFirstOne() {
        assertEquals(null, BubbleMemory(emptyMap<String, Any>()).chat(working = false))
    }

    @Test
    fun shouldOpenTheChatThatHermesWorksInEvenWithNewsElsewhere() {
        assertEquals("plants", BubbleMemory(news).chat(working = true))
    }

    @Test
    fun shouldAskForAnAnswerOnlyInTheLastChat() {
        val asked = mapOf("question" to "plants")

        assertEquals(
            listOf(true, false, false),
            listOf(asked + ("last" to "plants"), asked + ("last" to "lunch"), asked)
                .map { BubbleMemory(it).needsAnswer }
        )
    }

    @Test
    fun shouldOpenInTextUntilTheUserWantsLive() {
        val wanted = mapOf("apollo.live.opens_in_live" to true)

        assertEquals(
            listOf(false, true),
            listOf(emptyMap(), wanted).map { BubbleMemory(it).opensInLive }
        )
    }

    @Test
    fun shouldHoldAChatUntilDismissedButALiveCallAlways() {
        val shown = BubbleMemory(emptyMap<String, Any>())
        val dismissed = BubbleMemory(mapOf("dismissed" to true))

        assertEquals(
            listOf(true, false, true),
            listOf(
                shown.holdsChat("Lunch", isLive = false, isWorking = false),
                shown.holdsChat(null, isLive = false, isWorking = false),
                shown.holdsChat(null, isLive = true, isWorking = false)
            )
        )
        assertEquals(
            listOf(false, true),
            listOf(
                dismissed.holdsChat("Lunch", isLive = false, isWorking = false),
                dismissed.holdsChat("Lunch", isLive = true, isWorking = false)
            )
        )
    }

    @Test
    fun shouldHoldADismissedChatWhileHermesWorks() {
        val dismissed = BubbleMemory(mapOf("dismissed" to true))

        assertTrue(dismissed.holdsChat("Lunch", isLive = false, isWorking = true))
        assertFalse(dismissed.holdsChat(null, isLive = false, isWorking = true))
    }

    @Test
    fun shouldStayOnlyWhenWantedPairedAndNotRemoved() {
        val wanted = mapOf("always" to true, "paired" to true)

        assertEquals(
            listOf(true, false, false, false),
            listOf(
                wanted,
                wanted + ("dismissed" to true),
                wanted - "paired",
                wanted + ("always" to false)
            ).map { BubbleMemory(it).stays }
        )
    }
}
