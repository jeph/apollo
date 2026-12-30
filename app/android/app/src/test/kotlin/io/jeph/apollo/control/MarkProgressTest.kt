package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

private const val SHOWN = 1_000L
private const val BEGUN = 1_400L
private const val DONE = 1_500L

class MarkProgressTest {
    private fun finished(isDone: Boolean, shortestMs: Long = 0) = MarkProgress(shortestMs).apply {
        shown(SHOWN)
        begin(BEGUN)
        finish(DONE, isDone)
    }

    @Test
    fun shouldCountTheLeadFromTheFirstFrameOnTheScreen() {
        val progress = MarkProgress()
        val before = progress.leadLeft(SHOWN)
        progress.shown(SHOWN)
        progress.shown(SHOWN + 100)

        assertEquals(300L, before)
        assertEquals(
            listOf(300L, 200L, 0L, 0L),
            listOf(0, 100, 300, 5_000).map { progress.leadLeft(SHOWN + it) }
        )
        assertEquals(0.5f, progress.coming(SHOWN + 150))
    }

    @Test
    fun shouldFadeFasterThanItsSpreadWhenDone() {
        val progress = finished(isDone = true)

        assertEquals(
            listOf(1f to null, 0f to 0.5f, 0f to null),
            listOf(0, 150, 300).map { progress.left(DONE + it) to progress.spread(DONE + it) }
        )
        assertEquals(
            listOf(false, true),
            listOf(419, 420).map { progress.isOver(DONE + it) }
        )
    }

    @Test
    fun shouldOnlyFadeWhenNothingWasDone() {
        val progress = finished(isDone = false)

        assertEquals(null, progress.spread(DONE + 100))
        assertEquals(listOf(false, true), listOf(149, 150).map { progress.isOver(DONE + it) })
    }

    @Test
    fun shouldStayForItsShortestTimeOnlyWhenDone() {
        val done = finished(isDone = true, shortestMs = 450)
        val cutShort = finished(isDone = false, shortestMs = 450)

        assertEquals(1f to 0f, done.left(BEGUN + 450) to done.left(BEGUN + 600))
        assertEquals(0f, cutShort.left(DONE + 150))
    }

    @Test
    fun shouldKeepTheFirstEnd() {
        val progress = finished(isDone = false)

        progress.finish(DONE + 100, isDone = true)

        assertEquals(true, progress.isOver(DONE + 150))
    }

    @Test
    fun shouldNeverBeOverBeforeItIsFinished() {
        val progress = MarkProgress().apply { shown(SHOWN) }

        assertEquals(false, progress.isOver(SHOWN + 100_000))
    }
}
