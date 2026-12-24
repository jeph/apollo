package io.jeph.apollo.control

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ScreenActivityTest {
    private val activity = ScreenActivity()

    @Test
    fun shouldWaitUntilTheScreenIsQuiet() = runTest {
        val _ = launch {
            repeat(3) {
                delay(300)
                activity.changed()
            }
        }

        activity.settle(Pace.ACTION)

        assertEquals(900 + Pace.ACTION.quietMs, currentTime)
    }

    @Test
    fun shouldNotWaitForAScreenThatNeverRests() = runTest {
        val restless = launch {
            while (true) {
                delay(50)
                activity.changed()
            }
        }

        activity.settle(Pace.ACTION)
        restless.cancel()

        assertEquals(Pace.ACTION.longestMs, currentTime)
    }
}
