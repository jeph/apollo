package io.jeph.apollo.control

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Android refuses a screenshot that follows another one of the same target within 333 ms. */
internal const val SHOT_INTERVAL_MS = 350L

/** Spaces out the shots of each target. Only for the thread of [scope]. */
internal class SpacedShots<Target, Result>(
    private val scope: CoroutineScope,
    private val now: () -> Long,
    private val take: suspend (Target) -> Result
) {
    private class Recent<Result>(val startedAt: Long, val result: Deferred<Result>, val expiry: Job)

    private val recent = mutableMapOf<Target, Recent<Result>>()

    /** Shares a shot that something else asked for, if it was started at [since] or later. */
    suspend fun of(target: Target, since: Long): Result {
        while (true) {
            val last = recent[target] ?: break
            if (last.startedAt >= since) return last.result.await()
            last.expiry.join()
        }
        val result = scope.async { take(target) }
        val expiry = scope.launch {
            result.join()
            delay(SHOT_INTERVAL_MS)
            val _ = recent.remove(target)
        }
        recent[target] = Recent(now(), result, expiry)
        return result.await()
    }
}
