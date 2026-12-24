package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

private val UPRIGHT = ScreenArea(0, 0, 1080, 2400)
private val SIDEWAYS = ScreenArea(0, 0, 2400, 1080)

class PictureScaleTest {
    @Test
    fun shouldFindPlacesInBothOrientations() {
        val corner = PicturePoint(0, 0)

        assertEquals(
            listOf(
                ScreenPoint(0, 0),
                ScreenPoint(540, 1200),
                ScreenPoint(0, 0),
                ScreenPoint(1200, 540)
            ),
            listOf(
                UPRIGHT.pointAt(corner),
                UPRIGHT.pointAt(PicturePoint(352, 784)),
                SIDEWAYS.pointAt(corner),
                SIDEWAYS.pointAt(PicturePoint(784, 352))
            )
        )
    }

    @Test
    fun shouldKeepTheLastPixelOfThePictureOnTheDisplay() {
        assertEquals(ScreenPoint(1079, 2399), UPRIGHT.pointAt(PicturePoint(704, 1567)))
    }

    @Test
    fun shouldKnowNoPlacesOutsideThePicture() {
        assertEquals(
            List(4) { null },
            listOf(
                PicturePoint(-1, 0),
                PicturePoint(0, 1568),
                PicturePoint(705, 0),
                PicturePoint(1000, 500)
            ).map { UPRIGHT.pointAt(it) }
        )
    }

    @Test
    fun shouldNotScaleDisplaysThatFitInAPicture() {
        assertEquals(
            ScreenPoint(300, 900),
            ScreenArea(0, 0, 720, 1280).pointAt(PicturePoint(300, 900))
        )
    }
}
