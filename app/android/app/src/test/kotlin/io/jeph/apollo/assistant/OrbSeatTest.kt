package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.OrbPlace
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OrbSeatTest {
    private val rest = place(y = 2_000f)

    @Test
    fun shouldWaitAtTheBottomBeforeFlutterHasDrawn() {
        assertEquals(rest, OrbSeat(rest, stale = null).place)
    }

    @Test
    fun shouldStayPutWhileTheCardSlidesInFromBelow() {
        val seat = OrbSeat(rest, stale = null)

        val places = listOf(2_900f, 2_400f, 2_050f, 2_000f).map {
            seat.report(place(it))
            seat.place
        }

        assertEquals(List(4) { rest }, places)
    }

    @Test
    fun shouldFollowTheCardDownOnceItHasArrived() {
        val seat = OrbSeat(rest, stale = null)
        seat.report(place(y = 2_000f))

        seat.report(place(y = 2_300f))

        assertEquals(place(y = 2_300f), seat.place)
    }

    @Test
    fun shouldRiseWithACardWhoseSeatRestsHigher() {
        val seat = OrbSeat(rest, stale = null)
        seat.report(place(y = 2_400f))

        seat.report(place(y = 1_950f))

        assertEquals(place(y = 1_950f), seat.place)
    }

    @Test
    fun shouldIgnoreTheSeatLeftOverFromTheLastOpening() {
        val seat = OrbSeat(rest, stale = place(y = 1_400f))
        seat.report(place(y = 1_400f))
        seat.report(place(y = 2_900f))

        assertEquals(rest, seat.place)
    }

    @Test
    fun shouldAcceptTheOldSeatAgainAfterTheCardHasMoved() {
        val seat = OrbSeat(rest, stale = place(y = 1_400f))
        seat.report(place(y = 2_900f))

        seat.report(place(y = 1_400f))

        assertEquals(place(y = 1_400f), seat.place)
    }

    @Test
    fun shouldHideWhileTypingAndReturnToTheSeatAfterwards() {
        val seat = OrbSeat(rest, stale = null)
        seat.report(rest)

        seat.report(null)
        assertTrue(seat.hidden)

        seat.report(rest)
        assertFalse(seat.hidden)
    }

    private fun place(y: Float) = OrbPlace(centerX = 540f, centerY = y, diameter = 220f)
}
