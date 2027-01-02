package io.jeph.apollo.pilot.desktop

import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Delay
import kotlinx.coroutines.DisposableHandle
import kotlinx.coroutines.InternalCoroutinesApi
import kotlinx.coroutines.Runnable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

/** Coroutines that only run while somebody calls [advance], one after another and without a thread. */
internal class DrivenCoroutines : AutoCloseable {
    private val dispatcher = DrivenDispatcher()
    private var mistake: Throwable? = null

    val scope = CoroutineScope(
        SupervisorJob() + dispatcher +
            CoroutineExceptionHandler { _, error -> mistake = mistake ?: error }
    )

    /** The time of the latest [advance], in milliseconds. */
    val now get() = dispatcher.now

    /**
     * Runs everything that is due and returns when to call again, or null if nothing waits for a
     * time. Throws what a coroutine didn't catch.
     */
    fun advance(now: Long): Long? {
        val next = dispatcher.advance(now)
        mistake?.let {
            mistake = null
            throw it
        }
        return next
    }

    override fun close() {
        scope.cancel()
        dispatcher.advance(now)
    }
}

/** Implements [Delay], because coroutines would otherwise wait on a thread with the real clock. */
@OptIn(InternalCoroutinesApi::class)
private class DrivenDispatcher :
    CoroutineDispatcher(),
    Delay {
    private class Timer(val due: Long, val action: () -> Unit)

    private val ready = ArrayDeque<Runnable>()
    private val timers = mutableListOf<Timer>()
    var now = 0L
        private set

    override fun dispatch(context: CoroutineContext, block: Runnable) {
        ready += block
    }

    override fun scheduleResumeAfterDelay(
        timeMillis: Long,
        continuation: CancellableContinuation<Unit>
    ) {
        val timer = schedule(timeMillis) { continuation.resume(Unit) }
        continuation.invokeOnCancellation { timer.dispose() }
    }

    override fun invokeOnTimeout(
        timeMillis: Long,
        block: Runnable,
        context: CoroutineContext
    ): DisposableHandle = schedule(timeMillis, block::run)

    fun advance(to: Long): Long? {
        now = maxOf(now, to)
        runReady()
        while (true) {
            val timer = timers.minByOrNull { it.due } ?: return null
            if (timer.due > now) return timer.due
            timers -= timer
            timer.action()
            runReady()
        }
    }

    private fun runReady() {
        while (true) ready.removeFirstOrNull()?.run() ?: return
    }

    private fun schedule(timeMillis: Long, action: () -> Unit): DisposableHandle {
        val timer = Timer(now + timeMillis.coerceAtMost(Long.MAX_VALUE - now), action)
        timers += timer
        return DisposableHandle { timers -= timer }
    }
}
