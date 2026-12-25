package io.jeph.apollo.live.screen

/**
 * The cells of a video or an animation. They belong to it as long as any part of it moves, and so
 * does everything in the box around it.
 */
internal class PlayingCells(private val columns: Int, private val rows: Int) {
    private val movedAt = LongArray(columns * rows) { NEVER }
    private val movingSince = LongArray(columns * rows)
    private var playing = BooleanArray(columns * rows)
    val any get() = playing.any { it }

    operator fun contains(cell: Int) = playing[cell]

    fun follow(moved: List<Int>, now: Long) {
        for (cell in moved) {
            if (now - movedAt[cell] > ScreenRules.PAUSED_AFTER_MS) movingSince[cell] = now
            movedAt[cell] = now
            if (now - movingSince[cell] >= ScreenRules.PLAYING_AFTER_MS) playing[cell] = true
        }
        if (any) dropPaused(now)
    }

    fun addTouching(cells: List<Int>) =
        cells.filter { cell -> near(cell) { playing[it] } }.forEach { playing[it] = true }

    /** What didn't come to rest until [now] plays something, even if parts of it paused. */
    fun addMoving(now: Long) {
        for (cell in playing.indices) if (isMoving(cell, now)) playing[cell] = true
    }

    private fun isMoving(cell: Int, now: Long) = now - movedAt[cell] <= ScreenRules.PAUSED_AFTER_MS

    private fun dropPaused(now: Long) {
        val kept = BooleanArray(playing.size)
        for (cell in playing.indices) {
            if (playing[cell] && !kept[cell] && isMoving(cell, now)) keepWhole(cell, kept)
        }
        playing = kept
    }

    private fun keepWhole(start: Int, kept: BooleanArray) {
        val open = ArrayDeque(listOf(start))
        kept[start] = true
        var left = columns
        var right = 0
        var top = rows
        var bottom = 0
        while (open.isNotEmpty()) {
            val cell = open.removeFirst()
            left = minOf(left, cell % columns)
            right = maxOf(right, cell % columns)
            top = minOf(top, cell / columns)
            bottom = maxOf(bottom, cell / columns)
            val _ = near(cell) { neighbor ->
                if (playing[neighbor] && !kept[neighbor]) {
                    kept[neighbor] = true
                    open += neighbor
                }
                false
            }
        }
        for (row in top..bottom) {
            kept.fill(true, row * columns + left, row * columns + right + 1)
        }
    }

    private inline fun near(cell: Int, matches: (Int) -> Boolean) =
        isAnyNear(cell, columns, rows, matches)

    private companion object {
        const val NEVER = Long.MIN_VALUE / 2
    }
}

internal inline fun isAnyNear(
    cell: Int,
    columns: Int,
    rows: Int,
    matches: (Int) -> Boolean
): Boolean {
    val reach = ScreenRules.PLAYING_REACH
    val row = cell / columns
    val column = cell % columns
    for (y in maxOf(row - reach, 0)..minOf(row + reach, rows - 1)) {
        for (x in maxOf(column - reach, 0)..minOf(column + reach, columns - 1)) {
            if (matches(y * columns + x)) return true
        }
    }
    return false
}
