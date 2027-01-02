package io.jeph.apollo.pilot.desktop

import kotlin.coroutines.resume
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine

/** Something the other side has to do. It answers a step that has an [id]. */
internal class Step<out S>(val content: S, val id: Long?)

/** Steps for the other side, in order, and its answers. */
internal class Outbox<S, A> {
    private val steps = ArrayDeque<Step<S>>()
    private val waiting = mutableMapOf<Long, CancellableContinuation<A>>()
    private var lastId = 0L

    val first get() = steps.firstOrNull()

    fun removeFirst() {
        steps.removeFirst()
    }

    fun tell(content: S) {
        steps += Step(content, id = null)
    }

    /** Waits for the answer. A step that is cancelled before the other side saw it is taken back. */
    suspend fun ask(content: S): A = suspendCancellableCoroutine { continuation ->
        val id = ++lastId
        val step = Step(content, id)
        steps += step
        waiting[id] = continuation
        continuation.invokeOnCancellation {
            waiting -= id
            steps -= step
        }
    }

    /** Ignores answers that nobody waits for anymore. */
    fun answer(id: Long, answer: A) {
        waiting.remove(id)?.resume(answer)
    }
}
