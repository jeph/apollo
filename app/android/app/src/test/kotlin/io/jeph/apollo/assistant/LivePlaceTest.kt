package io.jeph.apollo.assistant

import io.jeph.apollo.overlay.DockPlace
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LivePlaceTest {
    private val store = object : LivePlaceStore {
        override var last: DockPlace? = null

        override fun save(place: DockPlace) {
            last = DockPlace(place.rightEdge, place.verticalPosition)
        }
    }

    @Test
    fun shouldFirstStartInTheBottomCornerAwayFromTheChatBubbles() {
        val besideRight = LivePlace.next(store, DockPlace(rightEdge = true, 0.47f))
        val besideLeft = LivePlace.next(store, DockPlace(rightEdge = false, 0.47f))

        assertFalse(besideRight.rightEdge)
        assertTrue(besideLeft.rightEdge)
        assertEquals(1f, besideRight.verticalPosition, 0f)
        assertEquals(1f, besideLeft.verticalPosition, 0f)
    }

    @Test
    fun shouldFirstStartInTheBottomRightCornerWithoutChatBubbles() {
        val place = LivePlace.next(store, chats = null)

        assertTrue(place.rightEdge)
        assertEquals(1f, place.verticalPosition, 0f)
    }

    @Test
    fun shouldStartWhereItWasLastDroppedEvenBesideTheChatBubbles() {
        LivePlace.next(store, chats = null).moveTo(rightEdge = false, verticalPosition = 0.3f)

        val next = LivePlace.next(store, DockPlace(rightEdge = false, 0.47f))

        assertFalse(next.rightEdge)
        assertEquals(0.3f, next.verticalPosition, 0f)
    }

    @Test
    fun shouldKeepFollowingTheChatBubblesUntilItIsDragged() {
        val place = LivePlace.next(store, DockPlace(rightEdge = true, 0.47f))
        place.moveTo(place.rightEdge, place.verticalPosition)

        assertTrue(LivePlace.next(store, DockPlace(rightEdge = false, 0.47f)).rightEdge)
    }
}
