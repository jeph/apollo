package io.jeph.apollo.overlay

import org.junit.Assert.assertEquals
import org.junit.Test

class FrameLoopTest {
    @Test
    fun shouldLeaveTheSameNumberOfRefreshesBetweenFrames() {
        val rates = listOf(60f, 90f, 120f, 144f).associateWith { display ->
            listOf(60, 30, 20).map { evenFrameRate(it, display) }
        }

        assertEquals(
            mapOf(
                60f to listOf(60f, 30f, 20f),
                90f to listOf(90f, 30f, 22.5f),
                120f to listOf(60f, 30f, 20f),
                144f to listOf(72f, 36f, 144f / 7)
            ),
            rates
        )
    }

    @Test
    fun shouldNotDrawTwiceAsOftenOnADisplayThatIsABitSlowerThanItSays() {
        assertEquals(59.94f, evenFrameRate(60, 119.88f), 0.01f)
        assertEquals(59.94f, evenFrameRate(60, 59.94f), 0.01f)
    }

    @Test
    fun shouldAskADisplayThatHasSlowedDownForEveryFrameItNeeds() {
        assertEquals(60f, evenFrameRate(60, 20f), 0f)
    }
}
