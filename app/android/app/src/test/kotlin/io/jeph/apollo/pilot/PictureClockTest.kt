package io.jeph.apollo.pilot

import org.junit.Assert.assertEquals
import org.junit.Test

private const val HOUR_MS = 3_600_000L

class PictureClockTest {
    private val clock = PictureClock()

    @Test
    fun shouldDateAPictureByThePhonesUptimeHoweverFarWebRtcsClockIsOff() {
        val _ = clock.showed(time = 7 * HOUR_MS, uptime = 2_000)

        assertEquals(2_600L, clock.uptimeOf(7 * HOUR_MS + 600, uptime = 3_100))
    }

    @Test
    fun shouldTrustTheReportThatArrivedWithTheLeastDelay() {
        val _ = clock.showed(time = 50_000, uptime = 1_090)
        val _ = clock.showed(time = 51_000, uptime = 2_010)
        val _ = clock.showed(time = 52_000, uptime = 3_070)

        assertEquals(3_510L, clock.uptimeOf(52_500, uptime = 4_000))
    }

    @Test
    fun shouldTakeAPictureForNewUntilItKnowsWebRtcsClock() {
        assertEquals(4_000L, clock.uptimeOf(50_000, uptime = 4_000))
    }
}
