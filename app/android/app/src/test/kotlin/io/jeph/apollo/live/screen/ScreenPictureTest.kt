package io.jeph.apollo.live.screen

import io.jeph.apollo.assistant.PictureSize
import org.junit.Assert.assertEquals
import org.junit.Test

class ScreenPictureTest {
    @Test
    fun shouldShrinkAPhoneTo720PixelsAcrossHoweverItIsHeld() {
        assertEquals(PictureSize(720, 1600), sharedPictureSize(1080, 2400))
        assertEquals(PictureSize(1600, 720), sharedPictureSize(2400, 1080))
    }

    @Test
    fun shouldKeepAVeryLongScreenWithin1600Pixels() {
        assertEquals(PictureSize(640, 1600), sharedPictureSize(1080, 2700))
    }

    @Test
    fun shouldNotEnlargeASmallApp() {
        assertEquals(PictureSize(600, 500), sharedPictureSize(600, 500))
    }
}
