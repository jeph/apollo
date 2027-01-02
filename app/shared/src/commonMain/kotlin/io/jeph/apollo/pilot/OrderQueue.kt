package io.jeph.apollo.pilot

import kotlinx.coroutines.channels.Channel

/** Skydive orders faster than a phone can act. What waits longer than this may be unwanted by now. */
private const val LONGEST_WAIT_MS = 3_000L

/** Skydive orders all of one plan, and what directly follows it, from pictures this close together. */
private const val SAME_PLAN_MS = 1_000L

/** What Skydive has ordered and the phone hasn't done yet. Main thread only. */
class OrderQueue(private val now: () -> Long) {
    private class Batch(val orders: List<Order>, val takenAt: Long)

    private val open = LinkedHashMap<String, Order>()
    private val declined = HashSet<String>()
    private var batches = Channel<Batch>(Channel.UNLIMITED)

    /** Time that Skydive or the user wanted to pass, which makes nothing late. */
    private var pausedMs = 0L
    private var pausedSince: Long? = null
    private val busyTime get() = (pausedSince ?: now()) - pausedMs
    val ids: Set<String> get() = open.keys

    fun add(orders: List<Order>) {
        for (order in orders) {
            if (order.command == SkydiveCommand.CancelConfirm) withdrawQuestion()
            open[order.id] = order
        }
        batches.trySend(Batch(orders, busyTime))
    }

    /** Skydive can take a question back even before the worker has shown it. */
    private fun withdrawQuestion() {
        var followsQuestion = false
        for (order in open.values) {
            if (order.command is SkydiveCommand.Confirm && order.id !in declined) {
                followsQuestion = true
            }
            if (followsQuestion) declined += order.id
        }
    }

    /** What the user declined, along with everything ordered before they did. */
    fun decline() {
        declined += ids
    }

    fun wasDeclined(id: String) = id in declined

    /** Waits for the next batch. Returns null if that one has waited too long. */
    suspend fun next(): List<Order>? {
        val batch = batches.receive()
        return batch.orders.takeIf { busyTime - batch.takenAt <= LONGEST_WAIT_MS }
    }

    suspend fun <T> pausing(pause: suspend () -> T): T {
        val since = now()
        pausedSince = since
        return try {
            pause()
        } finally {
            pausedSince = null
            pausedMs += now() - since
        }
    }

    fun finish(id: String) {
        open -= id
        declined -= id
    }

    /** Returns what was in it. */
    fun clear(): List<String> {
        batches = Channel(Channel.UNLIMITED)
        declined.clear()
        return open.keys.toList().also { open.clear() }
    }

    /** Not if [order] only ends the plan that is still being carried out. */
    fun isOverruledBy(order: Order): Boolean {
        val seenAt = order.seenAt?.takeIf { order.command.ends } ?: return false
        return open.values.any { it.wasSeenBefore(seenAt - SAME_PLAN_MS) }
    }
}

private val SkydiveCommand.ends
    get() = this == SkydiveCommand.Stop || this == SkydiveCommand.HangUp
