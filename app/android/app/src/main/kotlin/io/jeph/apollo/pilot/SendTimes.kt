package io.jeph.apollo.pilot

private const val SHORTEST_GAP_MS = 60L
private const val REPEAT_MS = 200L

/** Until then, an app has usually reacted to what was done to it. */
private const val REACTION_MS = 50L

/** When the next picture is due, in milliseconds. */
internal class SendTimes {
    private var earliest = 0L
    var dueAt = 0L
        private set

    fun changed(now: Long) {
        dueAt = minOf(dueAt, maxOf(now, earliest))
    }

    /** Skydive did something and waits for a picture, even if nothing changes. */
    fun awaited(now: Long) {
        dueAt = minOf(dueAt, now + REACTION_MS)
    }

    fun sent(now: Long) {
        earliest = now + SHORTEST_GAP_MS
        dueAt = now + REPEAT_MS
    }
}
