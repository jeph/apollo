package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Test

class CardRoomTest {
    @Test
    fun shouldFillAShortAreaUpToItsMarginsAtAnyDensity() {
        val margins = mapOf(374 to 19, 420 to 21, 462 to 23, 504 to 25)
        for ((dpi, margin) in margins) {
            for (areaHeight in 900..960) {
                val room = CardRoom(areaWidth = 2200, areaHeight, density = dpi / 160f)
                val height = 5_000.coerceAtMost(room.maxHeight)

                val tops = listOf(-300, 400, 2_000).map { room.top(wanted = it, height) }

                assertEquals("$dpi dpi", areaHeight - 2 * margin, height)
                assertEquals("$dpi dpi", listOf(margin, margin, margin), tops)
            }
        }
    }

    @Test
    fun shouldStayBesideTheBubbleAndInsideTheArea() {
        val room = CardRoom(areaWidth = 1080, areaHeight = 2220, density = 2.625f)

        assertEquals(840, room.width)
        assertEquals(51, room.left(onRight = true))
        assertEquals(189, room.left(onRight = false))
        assertEquals(700, room.top(wanted = 700, height = 800))
        assertEquals(2220 - 21 - 800, room.top(wanted = 1_900, height = 800))
    }
}
