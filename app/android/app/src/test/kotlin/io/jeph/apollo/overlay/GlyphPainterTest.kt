package io.jeph.apollo.overlay

import org.junit.Assert.assertEquals
import org.junit.Test

private const val CLEAR = 0
private const val INK = 0xff4c4f69.toInt()

class GlyphPainterTest {
    @Test
    fun shouldFindTheCenterOfTheVisiblePixelsInsideUnevenMargins() {
        val pixels = intArrayOf(
            CLEAR, CLEAR, CLEAR, CLEAR, CLEAR,
            CLEAR, CLEAR, CLEAR, CLEAR, CLEAR,
            CLEAR, CLEAR, CLEAR, INK, CLEAR,
            CLEAR, INK, CLEAR, CLEAR, CLEAR
        )

        assertEquals(GlyphCenter(2.5f, 3f), visibleCenter(pixels, width = 5))
    }

    @Test
    fun shouldUseTheMiddleOfTheCellWhenNothingIsVisible() {
        val pixels = IntArray(12) { CLEAR }

        assertEquals(GlyphCenter(2f, 1.5f), visibleCenter(pixels, width = 4))
    }
}
