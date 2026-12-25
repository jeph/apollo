package io.jeph.apollo.live.screen

/**
 * The cells of something that moves and then looks as before, such as the dock of a new phone, which
 * hops every two seconds to show that there is more below.
 */
internal class ReturningCells(private val columns: Int, private val rows: Int) {
    private val moved = BooleanArray(columns * rows)
    private val returning = BooleanArray(columns * rows)

    /** The next move can reach a little further between two looks. */
    operator fun contains(cell: Int) = isAnyNear(cell, columns, rows) { returning[it] }

    fun follow(cells: List<Int>) = cells.forEach { moved[it] = true }

    fun cameToRest(hasReturned: Boolean) {
        for (cell in moved.indices) if (hasReturned && moved[cell]) returning[cell] = true
        moved.fill(false)
    }

    fun clear() = returning.fill(false)
}
