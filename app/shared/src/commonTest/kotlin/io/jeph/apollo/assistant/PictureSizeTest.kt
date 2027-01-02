package io.jeph.apollo.assistant

import kotlin.test.Test
import kotlin.test.assertEquals

class PictureSizeTest {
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
}
