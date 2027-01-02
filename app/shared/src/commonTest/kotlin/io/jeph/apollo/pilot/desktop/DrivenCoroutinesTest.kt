package io.jeph.apollo.pilot.desktop

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

class DrivenCoroutinesTest {
    private val coroutines = DrivenCoroutines()
    private val events = mutableListOf<String>()

    @Test
    fun shouldRunWhatIsDueInTheOrderOfTime() {
        coroutines.advance(1_000)
        coroutines.scope.launch {
            delay(30)
            events += "slow"
        }
        coroutines.scope.launch {
            delay(10)
            events += "fast"
            delay(5)
            events += "fast again"
        }

        assertEquals(1_010, coroutines.advance(1_000))
        assertEquals(emptyList(), events)
        assertEquals(1_015, coroutines.advance(1_010))
        assertEquals(1_030, coroutines.advance(1_029))
        assertNull(coroutines.advance(1_030))
        assertEquals(listOf("fast", "fast again", "slow"), events)
    }

    @Test
    fun shouldCountDelaysFromTheRealTimeAfterALateCall() {
        coroutines.scope.launch {
            repeat(3) {
                delay(10)
                events += "${coroutines.now}"
            }
        }
        coroutines.advance(0)

        assertEquals(510, coroutines.advance(500))
        assertEquals(listOf("500"), events)
    }

    @Test
    fun shouldEndATimeout() {
        coroutines.scope.launch {
            events += "${withTimeoutOrNull(50) { awaitCancellation() }}"
        }

        assertEquals(50, coroutines.advance(0))
        assertNull(coroutines.advance(50))
        assertEquals(listOf("null"), events)
    }

    @Test
    fun shouldForgetACancelledDelay() {
        val job = coroutines.scope.launch {
            delay(10)
            events += "too late"
        }
        coroutines.advance(0)
        job.cancel()

        assertNull(coroutines.advance(5))
        assertNull(coroutines.advance(20))
        assertEquals(emptyList(), events)
    }

    @Test
    fun shouldThrowAMistakeOnceAndKeepRunningTheRest() {
        coroutines.scope.launch { error("broken") }
        coroutines.scope.launch {
            delay(10)
            events += "still here"
        }

        assertEquals(
            "broken",
            assertFailsWith<IllegalStateException> { coroutines.advance(0) }.message
        )
        assertNull(coroutines.advance(10))
        assertEquals(listOf("still here"), events)
    }

    @Test
    fun shouldLetCoroutinesCleanUpWhenItCloses() {
        coroutines.scope.launch {
            try {
                awaitCancellation()
            } finally {
                events += "released"
            }
        }
        coroutines.advance(0)

        coroutines.close()

        assertEquals(listOf("released"), events)
    }
}
