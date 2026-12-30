package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class GlidingAreaTest {
    @Test
    fun shouldGlideToWhereItMoved() {
        val area = GlidingArea(row(1))

        area.move(row(2), now = 1_000)

        assertEquals(
            listOf(100f, 187.5f, 200f),
            listOf(1_000L, 1_060L, 1_120L).map { area.at(it).top }
        )
    }

    @Test
    fun shouldGoOnFromWhereItIsWhenItMovesAgain() {
        val area = GlidingArea(row(1))

        area.move(row(2), now = 1_000)
        area.move(row(4), now = 1_060)

        assertEquals(
            listOf(187.5f, 400f),
            listOf(1_060L, 1_180L).map { area.at(it).top }
        )
    }
}
