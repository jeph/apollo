package io.jeph.apollo.control

internal object MarkTiming {
    /** How long the user sees what an action is about to be done to. */
    const val LEAD_MS = 300L

    /** Short, because the app may put something else under the mark once it has reacted. */
    const val FADE_MS = 150L
    const val SPREAD_MS = 300L
    const val BETWEEN_SPREADS_MS = 120L
    const val GLIDE_MS = 120L
    const val FOLLOW_MS = 50L

    /** An app starts to scroll at once but needs about this long to do it. */
    const val SCROLL_MS = 450L
    const val GLOW_MS = 1_000L
}

/** How far a mark has come. Times are in milliseconds, and shares go from 0 to 1. */
internal class MarkProgress(private val shortestMs: Long = 0) {
    private var shownAt: Long? = null
    private var begunAt: Long? = null
    private var finishedAt: Long? = null
    private var isDone = false

    val isFinished get() = finishedAt != null

    fun shown(now: Long) {
        shownAt = shownAt ?: now
    }

    /** How long the user should still see this before the action begins. */
    fun leadLeft(now: Long) = maxOf(0, (shownAt ?: now) + MarkTiming.LEAD_MS - now)

    fun begin(now: Long) {
        begunAt = begunAt ?: now
    }

    fun finish(now: Long, isDone: Boolean) {
        if (isFinished) return
        this.isDone = isDone
        finishedAt = begunAt?.takeIf { isDone }?.let { maxOf(now, it + shortestMs) } ?: now
    }

    fun coming(now: Long) = share(now, shownAt, MarkTiming.LEAD_MS)

    fun left(now: Long) = 1f - share(now, finishedAt, MarkTiming.FADE_MS)

    fun hasBegun(now: Long) = sinceBegun(now) != null

    fun sinceBegun(now: Long): Long? = begunAt?.let { now - it }?.takeIf { it >= 0 }

    /** Of the ring that goes out from what was done, or null while there is none. */
    fun spread(now: Long, delayMs: Long = 0): Float? {
        val start = finishedAt?.takeIf { isDone }?.plus(delayMs) ?: return null
        return share(now, start, MarkTiming.SPREAD_MS).takeIf { it > 0f && it < 1f }
    }

    fun isOver(now: Long): Boolean {
        val end = finishedAt ?: return false
        val after = MarkTiming.SPREAD_MS + MarkTiming.BETWEEN_SPREADS_MS
        return now >= end + if (isDone) after else MarkTiming.FADE_MS
    }
}

internal fun share(now: Long, start: Long?, durationMs: Long): Float =
    if (start == null) 0f else ((now - start).toFloat() / durationMs).coerceIn(0f, 1f)

internal fun easeOut(share: Float) = 1f - (1f - share) * (1f - share) * (1f - share)

internal fun mix(from: Float, to: Float, share: Float) = from + (to - from) * share
