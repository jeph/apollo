package io.jeph.apollo.assistant.orb

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BubbleOutfitTest {
    @Test
    fun shouldTakeNoRoomFromOtherAppsWithoutAHat() {
        val hatless = listOf(
            BubbleOutfit(BubbleStyle.PIP),
            BubbleOutfit(BubbleStyle.CLASSIC, PipHat.TOPHAT)
        )

        assertEquals(listOf(0 to 0, 0 to 0), hatless.map { it.reach to it.headroom })
    }

    @Test
    fun shouldTakeOnlyAsMuchRoomAsTheHatNeeds() {
        val rooms = PipHat.entries.associateWith { BubbleOutfit(BubbleStyle.PIP, it) }

        assertTrue(rooms.getValue(PipHat.CAP).headroom < rooms.getValue(PipHat.PARTY).headroom)
        val tooLarge = rooms.filterValues { it.headroom > HAT_REACH || it.reach > LIVE_REACH }
        assertEquals(emptyMap<PipHat, BubbleOutfit>(), tooLarge)
    }
}
