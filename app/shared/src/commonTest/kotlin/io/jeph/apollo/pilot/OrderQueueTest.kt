package io.jeph.apollo.pilot

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest

@OptIn(ExperimentalCoroutinesApi::class)
class OrderQueueTest {
    private fun order(
        id: String,
        seenAt: Long? = null,
        command: SkydiveCommand = SkydiveCommand.Release
    ) = Order(id, seenAt, command)

    private fun TestScope.queue() = OrderQueue { currentTime }

    @Test
    fun shouldOnlyHandOutWhatHasNotWaitedTooLong() = runTest {
        val queue = queue()
        queue.add(listOf(order("old")))
        delay(1)
        queue.add(listOf(order("new")))
        delay(3_000)

        assertEquals(listOf(null, listOf(order("new"))), List(2) { queue.next() })
    }

    @Test
    fun shouldNotCountAPauseAsWaiting() = runTest {
        val queue = queue()
        queue.add(listOf(order("before")))

        queue.pausing {
            delay(60_000)
            queue.add(listOf(order("meanwhile")))
            delay(60_000)
        }
        delay(3_000)

        assertEquals(
            listOf(listOf(order("before")), listOf(order("meanwhile"))),
            List(2) { queue.next() }
        )
    }

    @Test
    fun shouldOnlyLetAStopOverruleAnEarlierPlan() = runTest {
        val queue = queue()
        queue.add(listOf(order("a", seenAt = 5_000)))

        assertEquals(
            listOf(false, true, false, false),
            listOf(
                order("same plan", seenAt = 6_000, SkydiveCommand.Stop),
                order("later", seenAt = 6_001, SkydiveCommand.HangUp),
                order("no end", seenAt = 9_000),
                order("no time", seenAt = null, SkydiveCommand.Stop)
            ).map(queue::isOverruledBy)
        )
    }
}
