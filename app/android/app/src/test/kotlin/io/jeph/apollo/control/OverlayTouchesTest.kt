package io.jeph.apollo.control

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OverlayTouchesTest {
    private var now = 0L
    private val gesture = OwnGesture { now }
    private val guard = AnswerGuard()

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

    @Test
    fun shouldNotAcceptAnAnswerThatBeganInTheFirstHalfSecond() {
        guard.appeared(1000)

        assertFalse(guard.accepts(touchBegan = 1499, obscured = false))
        assertTrue(guard.accepts(touchBegan = 1500, obscured = false))
    }

    @Test
    fun shouldNotAcceptAnAnswerWhileSomethingCoversTheQuestion() {
        guard.appeared(1000)

        assertFalse(guard.accepts(touchBegan = 5000, obscured = true))
    }

    @Test
    fun shouldWaitAgainWhenTheQuestionReappears() {
        guard.appeared(1000)
        guard.appearing()

        assertFalse(guard.accepts(touchBegan = 5000, obscured = false))

        guard.appeared(5000)

        assertFalse(guard.accepts(touchBegan = 5499, obscured = false))
        assertTrue(guard.accepts(touchBegan = 5500, obscured = false))
    }
}
