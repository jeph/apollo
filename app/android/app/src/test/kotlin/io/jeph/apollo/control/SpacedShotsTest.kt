package io.jeph.apollo.control

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private const val SHOT_TAKES_MS = 40L

@OptIn(ExperimentalCoroutinesApi::class)
class SpacedShotsTest {
    private val taken = mutableListOf<Pair<String, Long>>()

    private fun TestScope.shots() = SpacedShots<String, Int>(backgroundScope, { currentTime }) {
        taken += it to currentTime
        delay(SHOT_TAKES_MS)
        taken.size
    }

    @Test
    fun shouldShareAShotThatIsNewEnough() = runTest {
        val shots = shots()

        val first = async { shots.of("mail", since = 0) }
        val second = async { shots.of("mail", since = 0) }

        assertEquals(1 to 1, first.await() to second.await())
        assertEquals(listOf("mail" to 0L), taken)
    }

    @Test
    fun shouldWaitUntilAndroidAllowsANewShotOfTheSameWindow() = runTest {
        val shots = shots()
        val old = shots.of("mail", since = 0)

        val new = shots.of("mail", since = currentTime)

        assertEquals(1 to 2, old to new)
        assertEquals(listOf("mail" to 0L, "mail" to SHOT_TAKES_MS + SHOT_INTERVAL_MS), taken)
    }

    @Test
    fun shouldNotWaitForTheShotOfAnotherWindow() = runTest {
        val shots = shots()

        val mail = async { shots.of("mail", since = 0) }
        val dialog = async { shots.of("dialog", since = 0) }
        val _ = mail.await() to dialog.await()

        assertEquals(listOf("mail" to 0L, "dialog" to 0L), taken)
    }
}
