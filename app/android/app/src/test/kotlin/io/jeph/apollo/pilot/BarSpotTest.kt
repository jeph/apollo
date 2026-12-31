package io.jeph.apollo.pilot

import io.jeph.apollo.control.ScreenArea
import org.junit.Assert.assertEquals
import org.junit.Test

class BarSpotTest {
    private val portrait = ScreenArea(0, 50, 400, 850)
    private val landscape = ScreenArea(50, 0, 850, 400)

    private fun moved(bar: ScreenArea, from: ScreenArea, to: ScreenArea) =
        BarSpot.of(bar, from).place(bar, to)

    @Test
    fun shouldStayExactlyWhereItWasPut() {
        val bar = ScreenArea(13, 377, 313, 477)

        assertEquals(bar, moved(bar, portrait, portrait))
    }

    @Test
    fun shouldStayInsideTheScreen() {
        assertEquals(
            ScreenArea(0, 750, 300, 850),
            moved(ScreenArea(-40, 900, 260, 1000), portrait, portrait)
        )
        assertEquals(
            ScreenArea(100, 50, 400, 150),
            moved(ScreenArea(250, -20, 550, 80), portrait, portrait)
        )
    }

    @Test
    fun shouldGoAlongWhenTheScreenTurns() {
        val atTheBottom = ScreenArea(100, 750, 400, 850)

        assertEquals(ScreenArea(550, 300, 850, 400), moved(atTheBottom, portrait, landscape))
    }

    @Test
    fun shouldBeInTheMiddleAfterABarThatFilledTheWidth() {
        val asWideAsTheScreen = ScreenArea(0, 50, 400, 150)

        assertEquals(
            ScreenArea(250, 0, 650, 100),
            moved(asWideAsTheScreen, portrait, landscape)
        )
    }

    @Test
    fun shouldStartAtTheTopWhenItIsAsTallAsTheScreen() {
        val tall = ScreenArea(50, 0, 350, 400)

        assertEquals(tall, moved(tall, ScreenArea(50, 0, 350, 400), ScreenArea(50, 0, 350, 400)))
    }
}
