package io.jeph.apollo.assistant

import io.jeph.apollo.overlay.DockPlace
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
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
    fun shouldLeaveTheTextFieldFreeOnlyWhileApolloIsInFront() {
        val place = LivePlace.next(store, chats = null)

        place.rest(isInFront = true, screenHeight = 884f)
        val inApollo = place.verticalPosition
        place.rest(isInFront = false, screenHeight = 884f)

        assertEquals(1f - 74f / 800f, inApollo, 0.001f)
        assertEquals(1f, place.verticalPosition, 0f)
        assertNull(store.last)
    }

    @Test
    fun shouldStayWhereItWasDroppedWhenApolloComesToTheFront() {
        val place = LivePlace.next(store, chats = null)
        place.moveTo(rightEdge = true, verticalPosition = 0.98f)

        place.rest(isInFront = true, screenHeight = 884f)

        assertEquals(0.98f, place.verticalPosition, 0f)
        assertEquals(
            0.98f,
            LivePlace.next(store, chats = null)
                .apply { rest(isInFront = true, screenHeight = 884f) }.verticalPosition,
            0f
        )
    }

    @Test
    fun shouldLeaveTheBubbleWhereItWasDroppedWhenTheCallEnds() {
        val ownPlace = DockPlace(rightEdge = true, 0.7f)
        val place = LivePlace.next(store, chats = null)
        place.rest(isInFront = false, screenHeight = 884f)
        place.moveTo(rightEdge = false, verticalPosition = 0.3f)

        place.leaveTo { ownPlace }

        assertFalse(ownPlace.rightEdge)
        assertEquals(0.3f, ownPlace.verticalPosition, 0f)
    }

    @Test
    fun shouldNotMoveTheBubbleForACallThatOnlyTheSheetShowed() {
        val ownPlace = DockPlace(rightEdge = false, 0.7f)

        LivePlace.next(store, chats = null).leaveTo { ownPlace }

        assertFalse(ownPlace.rightEdge)
        assertEquals(0.7f, ownPlace.verticalPosition, 0f)
    }

    @Test
    fun shouldKeepFollowingTheChatBubblesUntilItIsDragged() {
        val place = LivePlace.next(store, DockPlace(rightEdge = true, 0.47f))
        place.moveTo(place.rightEdge, place.verticalPosition)

        assertTrue(LivePlace.next(store, DockPlace(rightEdge = false, 0.47f)).rightEdge)
    }
}
