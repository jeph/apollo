package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class OverlayBoxTest {
    private val area = OverlayBox(10, 100, 410, 900)
    private val pillAtTop = OverlayBox(10, 100, 410, 160)
    private val pillAtBottom = OverlayBox(10, 840, 410, 900)

    @Test
    fun shouldStayWhenNothingIsInTheWay() {
        val bubble = OverlayBox(350, 500, 420, 570)

        assertEquals(pillAtBottom, placeOverlay(pillAtBottom, area, listOf(bubble)))
    }

    @Test
    fun shouldMoveToTheOtherEndWhenTheTargetIsUnderneath() {
        val targetAtTop = OverlayBox(20, 120, 60, 160)
        val targetAtBottom = OverlayBox(20, 850, 60, 890)

        assertEquals(pillAtBottom, placeOverlay(pillAtTop, area, listOf(targetAtTop)))
        assertEquals(pillAtTop, placeOverlay(pillAtBottom, area, listOf(targetAtBottom)))
    }

    @Test
    fun shouldSitNextToTheBubbleWhenBothEndsAreTaken() {
        val bubble = OverlayBox(350, 90, 420, 170)
        val target = OverlayBox(20, 850, 60, 890)

        assertEquals(
            OverlayBox(10, 170, 410, 230),
            placeOverlay(pillAtTop, area, listOf(bubble, target))
        )
    }

    @Test
    fun shouldCoverAsLittleAsPossibleWhenNoPlaceIsClear() {
        val list = OverlayBox(10, 100, 410, 860)

        assertEquals(pillAtBottom, placeOverlay(pillAtTop, area, listOf(list)))
    }

    @Test
    fun shouldComeBackOntoTheScreenAfterItTurned() {
        val landscape = OverlayBox(100, 10, 900, 410)
        val wanted = OverlayBox(320, 840, 680, 900)

        assertEquals(OverlayBox(320, 350, 680, 410), placeOverlay(wanted, landscape, emptyList()))
    }

    @Test
    fun shouldStartAtTheTopWhenItIsAsTallAsTheScreen() {
        val card = OverlayBox(10, 300, 410, 1100)

        assertEquals(area, placeOverlay(card, area, listOf(OverlayBox(350, 500, 420, 570))))
    }
}
