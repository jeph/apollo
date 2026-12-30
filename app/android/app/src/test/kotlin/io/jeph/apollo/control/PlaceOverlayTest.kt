package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class PlaceOverlayTest {
    private val area = ScreenArea(10, 100, 410, 900)
    private val pillAtTop = ScreenArea(10, 100, 410, 160)
    private val pillAtBottom = ScreenArea(10, 840, 410, 900)

    @Test
    fun shouldStayWhenNothingIsInTheWay() {
        val bubble = ScreenArea(350, 500, 420, 570)

        assertEquals(pillAtBottom, placeOverlay(pillAtBottom, area, listOf(bubble)))
    }

    @Test
    fun shouldMoveToTheOtherEndWhenTheTargetIsUnderneath() {
        val targetAtTop = ScreenArea(20, 120, 60, 160)
        val targetAtBottom = ScreenArea(20, 850, 60, 890)

        assertEquals(pillAtBottom, placeOverlay(pillAtTop, area, listOf(targetAtTop)))
        assertEquals(pillAtTop, placeOverlay(pillAtBottom, area, listOf(targetAtBottom)))
    }

    @Test
    fun shouldSitNextToTheBubbleWhenBothEndsAreTaken() {
        val bubble = ScreenArea(350, 90, 420, 170)
        val target = ScreenArea(20, 850, 60, 890)

        assertEquals(
            ScreenArea(10, 170, 410, 230),
            placeOverlay(pillAtTop, area, listOf(bubble, target))
        )
    }

    @Test
    fun shouldCoverAsLittleAsPossibleWhenNoPlaceIsClear() {
        val list = ScreenArea(10, 100, 410, 860)

        assertEquals(pillAtBottom, placeOverlay(pillAtTop, area, listOf(list)))
    }

    @Test
    fun shouldMakeRoomForWhatIsMarkedUnlessAFingerNeedsIt() {
        val marked = ScreenArea(10, 100, 410, 200)
        val finger = ScreenArea(20, 850, 60, 890)

        assertEquals(pillAtBottom, placeOverlay(pillAtTop, area, emptyList(), listOf(marked)))
        assertEquals(
            ScreenArea(10, 200, 410, 260),
            placeOverlay(pillAtTop, area, listOf(finger), listOf(marked))
        )
        assertEquals(
            pillAtTop,
            placeOverlay(pillAtBottom, area, listOf(finger), listOf(ScreenArea(10, 0, 410, 1000)))
        )
    }

    @Test
    fun shouldComeBackOntoTheScreenAfterItTurned() {
        val landscape = ScreenArea(100, 10, 900, 410)
        val wanted = ScreenArea(320, 840, 680, 900)

        assertEquals(ScreenArea(320, 350, 680, 410), placeOverlay(wanted, landscape, emptyList()))
    }

    @Test
    fun shouldStartAtTheTopWhenItIsAsTallAsTheScreen() {
        val card = ScreenArea(10, 300, 410, 1100)

        assertEquals(area, placeOverlay(card, area, listOf(ScreenArea(350, 500, 420, 570))))
    }
}
