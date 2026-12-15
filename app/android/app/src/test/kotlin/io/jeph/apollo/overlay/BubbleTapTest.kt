package io.jeph.apollo.overlay

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BubbleTapTest {
    @Test
    fun shouldCollapseThePanelWhenItsOpenChatIsTapped() {
        assertTrue(collapsesPanel(tapped = "trip", target = "trip"))
    }

    @Test
    fun shouldCollapseTheConversationListWhenTheLauncherIsTapped() {
        assertTrue(collapsesPanel(tapped = "", target = ""))
    }

    @Test
    fun shouldSwitchChatsWhenAnotherBubbleIsTapped() {
        assertFalse(collapsesPanel(tapped = "lunch", target = "trip"))
    }

    @Test
    fun shouldReturnToTheConversationListWhenTheLauncherIsTappedOverAChat() {
        assertFalse(collapsesPanel(tapped = "", target = "trip"))
    }

    @Test
    fun shouldStartANewConversationEvenWhenNoBubbleCollapsesThePanel() {
        assertFalse(collapsesPanel(tapped = null, target = null))
    }

    @Test
    fun shouldTreatAReleaseInsideTheTouchSlopAsATap() {
        assertFalse(exceedsSlop(dx = 6f, dy = -5f, slop = 8))
    }

    @Test
    fun shouldTreatADiagonalMoveBeyondTheTouchSlopAsADrag() {
        assertTrue(exceedsSlop(dx = 6f, dy = -6f, slop = 8))
    }
}
