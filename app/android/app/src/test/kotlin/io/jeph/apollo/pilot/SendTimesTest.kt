package io.jeph.apollo.pilot

import org.junit.Assert.assertEquals
import org.junit.Test

class SendTimesTest {
    private val times = SendTimes()

    @Test
    fun shouldSendTheFirstChangeAfterAPauseAtOnce() {
        times.sent(now = 1_000)

        times.changed(now = 1_100)

        assertEquals(1_100, times.dueAt)
    }

    @Test
    fun shouldSendOnlyAFewPicturesWhileTheScreenKeepsChanging() {
        var sent = 0
        for (now in 1_000L until 2_000L step 8) {
            times.changed(now)
            if (times.dueAt > now) continue
            times.sent(now)
            sent++
        }

        assertEquals(16, sent)
    }

    @Test
    fun shouldRepeatThePictureWhileNothingChanges() {
        times.sent(now = 1_000)

        assertEquals(1_200, times.dueAt)
    }

    @Test
    fun shouldNotLetSkydiveWaitForTheNextRepetition() {
        times.sent(now = 1_000)

        times.awaited(now = 1_010)

        assertEquals(1_060, times.dueAt)
    }

    @Test
    fun shouldNotPostponeAPictureThatIsDueEarlier() {
        times.sent(now = 1_000)

        times.awaited(now = 1_190)

        assertEquals(1_200, times.dueAt)
    }
}
