package io.jeph.apollo.assistant.orb.pip.hat

import io.jeph.apollo.assistant.orb.LIVE_REACH
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HatRoomTest {
    @Test
    fun shouldTakeNoRoomFromOtherAppsWithoutAHat() {
        val none: PipHat? = null

        assertEquals(0 to 0, none.reach to none.headroom)
    }

    @Test
    fun shouldTakeOnlyAsMuchRoomAsTheHatNeeds() {
        assertTrue(PipHat.CAP.headroom < PipHat.PARTY.headroom)
        val tooLarge = PipHat.entries.filter { it.headroom > HAT_REACH || it.reach > LIVE_REACH }
        assertEquals(emptyList<PipHat>(), tooLarge)
    }
}
