package io.jeph.apollo.overlay

import io.jeph.apollo.overlay.TouchPhase.DOWN
import io.jeph.apollo.overlay.TouchPhase.MOVE
import io.jeph.apollo.overlay.TouchPhase.UP
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

private const val LEFT = 27f
private const val RIGHT = 973f

class FloatingDockTest {
    private val place = DockPlace(rightEdge = true, verticalPosition = 0.5f)
    private val dock = FloatingDock(place).apply { enter(width = 1_000f, height = 800f) }
    private val spot get() = dock.bubble.centerX to dock.bubble.centerY

    private fun touch(phase: TouchPhase, x: Float, y: Float, speedX: Float = 0f) =
        dock.touch(phase, x, y, speedX, speedY = 0f)

    private fun wait(seconds: Float, rate: Int = 60) = repeat((seconds * rate).toInt()) {
        dock.advance(1f / rate)
    }

    private fun dropOnX() {
        touch(DOWN, RIGHT, 400f)
        wait(seconds = 0.5f)
        touch(MOVE, 490f, 690f)
        touch(UP, 490f, 690f)
    }

    @Test
    fun shouldNeedNoFramesAtRest() {
        assertEquals(RIGHT to 400f, spot)
        assertFalse(dock.isMoving)

        touch(DOWN, RIGHT, 400f)
        assertTrue(dock.isMoving)
        assertTrue(touch(UP, RIGHT, 400f))

        assertFalse(dock.isMoving)
    }

    @Test
    fun shouldShowTheXOnceTheMouseIsStill() {
        touch(DOWN, RIGHT, 400f)
        wait(seconds = 0.08f)
        assertFalse(dock.isDragged)

        wait(seconds = 0.08f)
        assertTrue(dock.isDragged)
        assertTrue(dock.bubble.reveal in 0.1f..0.9f)

        wait(seconds = 0.2f)
        assertEquals(1f, dock.bubble.reveal)
        assertFalse(dock.isMoving)
    }

    @Test
    fun shouldFlyAsFarOnAFastDisplayAsOnASlowOne() {
        fun flight(rate: Int): Pair<Float, Float> {
            dock.enter(width = 1_000f, height = 800f)
            place.moveTo(rightEdge = true, verticalPosition = 0.5f)
            dock.enter(width = 1_000f, height = 800f)
            touch(DOWN, RIGHT, 400f)
            touch(MOVE, RIGHT - 60, 400f)
            touch(UP, RIGHT - 60, 400f, speedX = -1_500f)
            wait(seconds = 0.25f, rate)
            return spot
        }

        val (slow) = flight(rate = 60)
        val (fast) = flight(rate = 240)

        assertEquals(slow, fast, absoluteTolerance = 4f)
    }

    @Test
    fun shouldLandAndRestAtTheOtherEdge() {
        touch(DOWN, RIGHT, 400f)
        touch(MOVE, 300f, 250f)
        touch(UP, 300f, 250f)
        wait(seconds = 5f)

        assertEquals(LEFT to 250f, spot)
        assertFalse(dock.isMoving)
        assertFalse(dock.isDragged)
        assertFalse(place.rightEdge)
    }

    @Test
    fun shouldBeCaughtOnTheWayHomeFromElsewhere() {
        dock.flyHome(x = 300f, y = 700f)
        assertEquals(300f to 700f, spot)
        assertTrue(dock.isDragged)

        touch(DOWN, 310f, 690f)
        wait(seconds = 0.05f)
        assertEquals(300f to 700f, spot)
        assertFalse(touch(UP, 310f, 690f))
        wait(seconds = 5f)

        assertEquals(RIGHT to 400f, spot)
        assertFalse(dock.isDragged)
    }

    @Test
    fun shouldShrinkIntoTheXAndBeGone() {
        dropOnX()
        assertEquals(1, dock.captures)
        assertFalse(dock.isGone)
        wait(seconds = 0.05f)
        assertTrue(dock.bubble.size < 1f)

        wait(seconds = 0.5f)
        assertTrue(dock.isGone)
        assertFalse(dock.isMoving)
        assertFalse(touch(DOWN, 500f, 700f))

        dock.enter(width = 1_000f, height = 800f)
        assertFalse(dock.isGone)
        assertEquals(1f, dock.bubble.size)
    }

    @Test
    fun shouldIgnoreTheMouseOnTheWayIntoTheX() {
        dropOnX()

        assertFalse(touch(DOWN, 500f, 700f))
        wait(seconds = 0.5f)

        assertTrue(dock.isGone)
    }

    @Test
    fun shouldBeThereAtOnceWithoutAnimations() {
        dock.isAnimated = false

        touch(DOWN, RIGHT, 400f)
        wait(seconds = 0.12f)
        assertEquals(1f, dock.bubble.reveal)
        touch(MOVE, 300f, 250f)
        touch(UP, 300f, 250f)
        assertEquals(LEFT to 250f, spot)

        touch(DOWN, LEFT, 250f)
        wait(seconds = 0.12f)
        touch(MOVE, 500f, 700f)
        touch(UP, 500f, 700f)
        assertTrue(dock.isGone)
    }

    @Test
    fun shouldEndItsWayWhenTheAnimationsAreTurnedOff() {
        touch(DOWN, RIGHT, 400f)
        touch(MOVE, 300f, 250f)
        touch(UP, 300f, 250f)
        dock.isAnimated = false
        assertEquals(LEFT to 250f, spot)
        assertFalse(dock.isMoving)

        dock.isAnimated = true
        place.moveTo(rightEdge = true, verticalPosition = 0.5f)
        dock.enter(width = 1_000f, height = 800f)
        dropOnX()
        dock.isAnimated = false
        assertTrue(dock.isGone)
    }

    @Test
    fun shouldStayUnderTheMouseOnAnotherDisplay() {
        touch(DOWN, RIGHT, 400f)
        touch(MOVE, 1_120f, 300f)

        dock.cross(width = 500f, height = 600f, dx = -1_020f, dy = 50f)
        assertEquals(100f to 350f, spot)
        touch(MOVE, 130f, 350f)
        touch(UP, 130f, 350f)
        wait(seconds = 5f)

        assertEquals(LEFT to 350f, spot)
    }
}
