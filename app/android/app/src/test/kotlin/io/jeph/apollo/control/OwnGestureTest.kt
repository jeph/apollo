package io.jeph.apollo.control

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OwnGestureTest {
    private var now = 0L
    private val gesture = OwnGesture { now }

    @Test
    fun shouldCountTouchesAsTheUsersWhenApolloMadeNoGesture() {
        assertFalse(gesture.made(touchTime = 1000))
    }

    @Test
    fun shouldIgnoreTouchesUntilTheGestureEnds() {
        now = 1000
        gesture.started()

        assertFalse(gesture.made(touchTime = 999))
        assertTrue(gesture.made(touchTime = 1000))
        assertTrue(gesture.made(touchTime = 9000))
    }

    @Test
    fun shouldIgnoreTouchesThatAndroidDatesShortlyAfterTheGesture() {
        now = 1000
        gesture.started()
        now = 1200
        gesture.ended()

        assertTrue(gesture.made(touchTime = 1700))
        assertFalse(gesture.made(touchTime = 1701))
    }

    @Test
    fun shouldIgnoreTheNextGestureToo() {
        now = 1000
        gesture.started()
        now = 1200
        gesture.ended()
        now = 2000
        gesture.started()

        assertFalse(gesture.made(touchTime = 1900))
        assertTrue(gesture.made(touchTime = 2300))
    }
}
