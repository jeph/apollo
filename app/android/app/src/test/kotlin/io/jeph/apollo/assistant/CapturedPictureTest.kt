package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CapturedPictureTest {
    @Test
    fun shouldLimitTheLongEdgeAndKeepTheShape() {
        assertEquals(PictureSize(705, 1568), fittedSize(1080, 2400))
        assertEquals(PictureSize(1568, 705), fittedSize(2400, 1080))
    }

    @Test
    fun shouldNeverEnlargeASmallScreen() {
        assertEquals(PictureSize(720, 1568), fittedSize(720, 1568))
        assertEquals(PictureSize(480, 800), fittedSize(480, 800))
    }

    @Test
    fun shouldRecogniseAHiddenAppBetweenVisibleSystemBars() {
        val screen = screen(BLACK) { x, y -> if (y == 0 || y == 5 || x == 3) WHITE else null }

        assertTrue(screen.isBlack(PictureArea(left = 0, top = 1, right = 3, bottom = 5)))
    }

    @Test
    fun shouldNotMistakeADarkAppForAHiddenOne() {
        assertFalse(screen(NEARLY_BLACK).isBlack(EVERYTHING))
    }

    @Test
    fun shouldNotMistakeSparseTextOnBlackForAHiddenApp() {
        val screen = screen(BLACK) { x, y -> if (x == 3 && y == 5) NEARLY_BLACK else null }

        assertFalse(screen.isBlack(EVERYTHING))
    }

    @Test
    fun shouldNotCallAnAppHiddenWhenNoneOfItIsVisible() {
        assertFalse(screen(BLACK).isBlack(PictureArea(left = 0, top = 4, right = 4, bottom = 3)))
    }

    @Test
    fun shouldLowerTheQualityUntilThePictureFits() {
        val limit = 1024 * 1024
        val picture = fittingJpeg { quality -> ByteArray(limit + quality - 60) }

        assertEquals(limit, picture?.size)
    }

    @Test
    fun shouldGiveUpWhenNoQualityFits() {
        assertNull(fittingJpeg { ByteArray(1024 * 1024 + 1) })
    }

    private fun screen(color: Int, pixel: (x: Int, y: Int) -> Int? = { _, _ -> null }) =
        List(6) { y -> IntArray(4) { x -> pixel(x, y) ?: color } }

    private fun List<IntArray>.isBlack(area: PictureArea) = isBlack(area) { y, row ->
        this[y].copyInto(row, 0, area.left, area.right)
    }

    private companion object {
        const val BLACK = 0xff000000.toInt()
        const val NEARLY_BLACK = 0xff010000.toInt()
        const val WHITE = 0xffffffff.toInt()
        val EVERYTHING = PictureArea(left = 0, top = 0, right = 4, bottom = 6)
    }
}
