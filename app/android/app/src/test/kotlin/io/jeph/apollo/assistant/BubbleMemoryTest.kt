package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.BubbleStyle
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BubbleMemoryTest {
    private val news = mapOf(
        "news.lunch" to "1700000000000:7",
        "news.travel" to "1700000900000:0",
        "last" to "plants",
        "view" to "chats"
    )

    @Test
    fun shouldOpenTheChatWithTheNewestNewsBeforeTheLastOne() {
        val memory = BubbleMemory(news)

        assertEquals(true to "travel", memory.hasNews to memory.chat(working = false))
    }

    @Test
    fun shouldOpenWhatTheSheetShowedLastWhenNothingIsNew() {
        val memory = BubbleMemory(mapOf("last" to "plants", "view" to "new"))

        assertEquals(false to null, memory.hasNews to memory.chat(working = false))
    }

    @Test
    fun shouldOpenTheNewestChatBeforeTheSheetHasShownAny() {
        assertEquals("plants", BubbleMemory(mapOf("last" to "plants")).chat(working = false))
    }

    @Test
    fun shouldOpenTheChatThatWaitsForAnAnswerWhateverTheSheetShowedLast() {
        val memory = BubbleMemory(
            mapOf("last" to "plants", "question" to "plants", "view" to "chats")
        )

        assertEquals("plants", memory.chat(working = false))
    }

    @Test
    fun shouldTellANewChatFromOtherViews() {
        assertEquals(
            listOf(true to false, true to false, false to true, false to false, false to false),
            listOf(null, "new", "chat:new", "chats", "inbox")
                .map { BubbleMemory(mapOf("view" to it)) }
                .map { it.showedNewChat to it.showedChat }
        )
    }

    @Test
    fun shouldShowTheChosenStyleOrTheClassicOne() {
        assertEquals(
            listOf(BubbleStyle.CLASSIC, BubbleStyle.PIP, BubbleStyle.CLASSIC),
            listOf(null, "pip", "from a later version")
                .map { BubbleMemory(mapOf("style" to it)).outfit.style }
        )
    }

    @Test
    fun shouldWearTheChosenHatOrNone() {
        assertEquals(
            listOf(null, null, PipHat.SUNHAT, null),
            listOf(null, "none", "sunhat", "from a later version")
                .map { BubbleMemory(mapOf("pip.hat" to it)).outfit.hat }
        )
    }

    @Test
    fun shouldWearTheHatOfAHolidayOnlyOnceTheUserWantsThat() {
        assertEquals(
            listOf(PipHat.FEZ, PipHat.FEZ, PipHat.TURKEY, PipHat.TURKEY),
            listOf(
                mapOf("pip.hat" to "fez"),
                mapOf("pip.hat" to "fez", "pip.hat.holidays" to false),
                mapOf("pip.hat" to "fez", "pip.hat.holidays" to true),
                mapOf("pip.hat" to "none", "pip.hat.holidays" to true)
            ).map { BubbleMemory(it, todaysHat = PipHat.TURKEY).outfit.hat }
        )
    }

    @Test
    fun shouldKnowWhenPipGetsSleepyAndFallsAsleep() {
        assertEquals(
            listOf(
                Bedtime(awake = 3, sleepy = 5),
                Bedtime(awake = 10, sleepy = 0),
                Bedtime(awake = null, sleepy = null)
            ),
            listOf(
                emptyMap(),
                mapOf("pip.awake" to 10L, "pip.sleepy" to 0L),
                mapOf("pip.awake" to -1L, "pip.sleepy" to -1L)
            ).map { BubbleMemory(it).bedtime }
        )
    }

    @Test
    fun shouldHaveNoChatToOpenBeforeTheFirstOne() {
        assertEquals(null, BubbleMemory(emptyMap<String, Any>()).chat(working = false))
    }

    @Test
    fun shouldOpenWhatTheSheetShowedLastWhileHermesWorksEvenWithNews() {
        assertEquals(null, BubbleMemory(news).chat(working = true))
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
    fun shouldShowTheBubbleOfAKeptChatUntilDismissedButOfALiveCallAlways() {
        val shown = BubbleMemory(emptyMap<String, Any>())
        val dismissed = BubbleMemory(mapOf("dismissed" to true))

        assertEquals(
            listOf(true, false, true),
            listOf(
                shown.showsBubble(isLive = false, keepsChat = true),
                shown.showsBubble(isLive = false, keepsChat = false),
                shown.showsBubble(isLive = true, keepsChat = false)
            )
        )
        assertEquals(
            listOf(false, true),
            listOf(
                dismissed.showsBubble(isLive = false, keepsChat = true),
                dismissed.showsBubble(isLive = true, keepsChat = true)
            )
        )
    }

    @Test
    fun shouldShowTheBubbleWithoutAKeptChatWhenItAlwaysStays() {
        val always = BubbleMemory(mapOf("always" to true, "paired" to true))

        assertTrue(always.showsBubble(isLive = false, keepsChat = false))
    }

    @Test
    fun shouldHoldAChatWithoutItsBubbleOnlyWhileHermesWorks() {
        val shown = BubbleMemory(emptyMap<String, Any>())
        val dismissed = BubbleMemory(mapOf("dismissed" to true))

        assertTrue(shown.holdsChat(isLive = false, keepsChat = false, isWorking = true))
        assertFalse(shown.holdsChat(isLive = false, keepsChat = false, isWorking = false))
        assertTrue(dismissed.holdsChat(isLive = false, keepsChat = true, isWorking = true))
        assertFalse(dismissed.holdsChat(isLive = false, keepsChat = true, isWorking = false))
    }

    @Test
    fun shouldStayWhilePinnedUntilRemoved() {
        val pinned = mapOf("pinned" to true, "paired" to true)

        assertEquals(
            listOf(true, false, false),
            listOf(pinned, pinned + ("dismissed" to true), pinned - "paired")
                .map { BubbleMemory(it).stays }
        )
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
