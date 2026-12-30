package io.jeph.apollo.control

/** [isMoving] tells whether Android's animations are on. Without them, a mark stands still. */
internal class Moment {
    var ms = 0L
    var isMoving = true
}

internal fun MarkProgress.come(at: Moment) = if (at.isMoving) easeOut(coming(at.ms)) else 1f

internal fun MarkProgress.alpha(at: Moment) = come(at) * left(at.ms)

/** One for each time that a finger lets go. */
internal fun MarkProgress.spreads(at: Moment, touch: TouchManner?): List<Float> {
    if (!at.isMoving) return emptyList()
    val count = if (touch == TouchManner.DOUBLE_TAP) 2 else 1
    return (0 until count).mapNotNull { spread(at.ms, it * MarkTiming.BETWEEN_SPREADS_MS) }
}
