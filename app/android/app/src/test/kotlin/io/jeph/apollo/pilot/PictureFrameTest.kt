package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.ScreenPoint
import org.junit.Assert.assertEquals
import org.junit.Test

class PictureFrameTest {
    private val upright = ScreenArea(0, 0, 1080, 2424)
    private val picture = PictureFrame.of(upright)

    @Test
    fun shouldHaveEvenEdges() {
        assertEquals(PictureFrame(698, 1568), picture)
        assertEquals(PictureFrame(704, 1568), PictureFrame.of(ScreenArea(0, 0, 1080, 2400)))
    }

    @Test
    fun shouldFindTheSamePlaceOnTheDisplay() {
        val corners = listOf(PicturePoint(0, 0), PicturePoint(697, 1567))

        assertEquals(
            listOf(ScreenPoint(0, 0), ScreenPoint(1079, 2423)),
            corners.map { picture.onDisplay(it, upright) }
        )
    }

    @Test
    fun shouldFindThePlaceOnADisplayThatWasTurned() {
        val turned = ScreenArea(0, 0, 2424, 1080)

        assertEquals(
            listOf(ScreenPoint(1213, 541), ScreenPoint(1213, 0)),
            listOf(PicturePoint(349, 784), PicturePoint(349, 10))
                .map { picture.onDisplay(it, turned) }
        )
    }

    @Test
    fun shouldEncloseAnAreaOfTheDisplayWithEvenEdges() {
        assertEquals(
            ScreenArea(30, 86, 668, 162),
            picture.around(ScreenArea(48, 135, 1032, 249), upright)
        )
        assertEquals(
            ScreenArea(0, 1500, 698, 1568),
            picture.around(ScreenArea(0, 2320, 1080, 2424), upright)
        )
    }

    @Test
    fun shouldKeepAScrollingFingerAwayFromTheEdges() {
        assertEquals(1000 to 300, glide(at = 1000, distance = -700, edge = 1568))
        assertEquals(1427 to 141, glide(at = 1500, distance = -9_000, edge = 1568))
        assertEquals(141 to 541, glide(at = 0, distance = 400, edge = 1568))
    }
}
