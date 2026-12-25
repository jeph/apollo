package io.jeph.apollo.live.screen

internal enum class ScreenFinding { NOTHING, CHANGED, STILL }

/** Finds out when the screen shows something new, and when that has come to rest. */
internal class ScreenChanges {
    private var last: ScreenSample? = null
    private var pictured: ScreenSample? = null
    private var playing = PlayingCells(0, 0)
    private var returning = ReturningCells(0, 0)
    private var isPictureDue = true
    private var awaySince: Long? = null
    private var changedAt = 0L
    private var movedAt = 0L

    private val pictureAt
        get() = minOf(
            movedAt + ScreenRules.STILL_AFTER_MS,
            changedAt + ScreenRules.PICTURE_AFTER_MS
        )

    private val returnAt
        get() = awaySince?.let {
            minOf(movedAt + ScreenRules.STILL_AFTER_MS, it + ScreenRules.BACK_AFTER_MS)
        }

    /** False while Android's question can still be on its way off the screen. */
    val hasComeToRest get() = pictured != null

    /** When to look again if no new frame comes, or null if nothing can come of it. */
    fun nextLook(now: Long): Long? = returnAt ?: when {
        isPictureDue -> pictureAt
        playing.any -> now + ScreenRules.PAUSED_AFTER_MS
        else -> null
    }

    fun look(sample: ScreenSample, now: Long): ScreenFinding {
        val previous = last?.takeIf(sample::fits)
        last = sample
        if (previous == null) {
            pictured = null
            playing = PlayingCells(sample.columns, sample.rows)
            returning = ReturningCells(sample.columns, sample.rows)
            expectPicture(now)
            return ScreenFinding.NOTHING
        }
        follow((0 until sample.cells).filter { sample.hasChanged(it, previous) }, sample, now)
        return when {
            !isPictureDue && hasChanged(sample, now) -> {
                expectPicture(now)
                ScreenFinding.CHANGED
            }

            isPictureDue && now >= pictureAt -> {
                if (now < movedAt + ScreenRules.STILL_AFTER_MS) playing.addMoving(now)
                isPictureDue = false
                returning.cameToRest(hasReturned = !showsSomethingNew(sample, besides = { false }))
                pictured = sample
                ScreenFinding.STILL
            }

            else -> ScreenFinding.NOTHING
        }
    }

    private fun expectPicture(now: Long) {
        isPictureDue = true
        awaySince = null
        changedAt = now
        movedAt = now
    }

    private fun follow(moved: List<Int>, sample: ScreenSample, now: Long) {
        playing.follow(moved, now)
        returning.follow(moved)
        val others = moved.filterNot(playing::contains)
        if (others.size < sample.share(ScreenRules.CHANGED_SHARE)) playing.addTouching(others)
        val isStirring = moved.count { !isIgnored(it) } >= sample.share(ScreenRules.MOVING_SHARE)
        if (isStirring) movedAt = now
    }

    /** Where something came back before, even what plays may turn out to be new. */
    private fun isIgnored(cell: Int) = cell in playing && cell !in returning

    /** What usually comes back gets the time to do so. */
    private fun hasChanged(sample: ScreenSample, now: Long): Boolean {
        val away =
            (awaySince ?: now).takeIf { showsSomethingNew(sample, besides = ::isIgnored) }
        awaySince = away
        if (away == null) return false
        val staysAway = now >= away + ScreenRules.BACK_AFTER_MS ||
            showsSomethingNew(sample) { it in playing || it in returning }
        if (staysAway) returning.clear()
        return staysAway || now >= movedAt + ScreenRules.STILL_AFTER_MS
    }

    private fun showsSomethingNew(sample: ScreenSample, besides: (Int) -> Boolean): Boolean {
        val pictured = pictured ?: return true
        val cells = 0 until sample.cells
        return cells.count { sample.hasChanged(it, pictured) && !besides(it) } >=
            sample.share(ScreenRules.CHANGED_SHARE) ||
            cells.count { pictured.isCovered(it) && !sample.isCovered(it) } >=
            sample.share(ScreenRules.UNCOVERED_SHARE)
    }
}

private fun ScreenSample.share(share: Float) = cells * share
