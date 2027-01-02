package io.jeph.apollo.overlay

import io.jeph.apollo.overlay.TouchPhase.CANCEL
import io.jeph.apollo.overlay.TouchPhase.DOWN
import io.jeph.apollo.overlay.TouchPhase.MOVE
import io.jeph.apollo.overlay.TouchPhase.UP
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

private const val LEFT = 27f
private const val RIGHT = 973f

/** A work area of 1000 x 800 with one pixel for each dp, and a bubble in the middle of the right. */
private class Desk(private val isAnimated: Boolean = true) :
    DragSurface,
    DockStage {
    override val density = 1f
    override val slop = 8
    override var width = 1_000f
    override var height = 800f
    val home = DockPlace(rightEdge = true, verticalPosition = 0.5f)
    var other: DockPlace? = null
    override var taken = emptyList<StagePart>()
    val drag = BubbleDrag(this)
    val dock = BubbleDock(this, drag, this, { home }, { other })
    var awaitsHold = false
        private set
    var isGone = false
        private set
    override val bubbleX get() = drag.centerX
    override val bubbleY get() = drag.centerY
    val spot get() = bubbleX to bubbleY

    init {
        dock.reposition()
    }

    override fun startHoldTimer(millis: Long) {
        awaitsHold = true
    }

    override fun stopHoldTimer() {
        awaitsHold = false
    }

    override fun captured() = Unit

    override fun measure() = Unit

    override fun stop() {
        drag.hold.cancel()
        drag.stop()
    }

    override fun rest(x: Float, y: Float) = drag.moveTo(x, y)

    override fun lift(x: Float, y: Float) = drag.aim(width / 2, height)

    override fun drag(x: Float, y: Float) = drag.follow(x, y)

    override fun fly(flight: Flight) {
        if (isAnimated) drag.flight = flight else dock.reposition()
    }

    override fun sink(right: Boolean) {
        dock.stop()
        isGone = true
    }

    fun holdStill() {
        awaitsHold = false
        dock.held()
        drag.revealTarget(1f)
    }

    fun advance(frames: Int) = repeat(frames) { advance() }

    private fun advance() {
        val flight = drag.flight ?: return
        drag.advance(time = 0.016f)
        drag.moveTo(flight.x.position, flight.y.position)
        if (flight.hasLanded) dock.reposition()
    }
}

class BubbleDockTest {
    private val desk = Desk()
    private val dock = desk.dock

    private fun flickLeft() {
        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, RIGHT - 60, 400f)
        dock.touch(UP, RIGHT - 60, 400f, speedX = -1_500f)
    }

    @Test
    fun shouldTellATapFromADrag() {
        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, RIGHT + 3, 402f)

        assertTrue(dock.touch(UP, RIGHT + 3, 402f))
        assertEquals(RIGHT to 400f, desk.spot)
        assertFalse(dock.isBusy)
    }

    @Test
    fun shouldFollowTheFingerAndFlyToTheNearestEdge() {
        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, 300f, 250f)
        assertEquals(300f to 250f, desk.spot)

        assertFalse(dock.touch(UP, 300f, 250f))
        assertTrue(dock.isDragged)
        desk.advance(frames = 200)

        assertFalse(dock.isBusy)
        assertEquals(LEFT to 250f, desk.spot)
    }

    @Test
    fun shouldCrossTheAreaWhenItIsFlicked() {
        flickLeft()
        desk.advance(frames = 200)

        assertEquals(LEFT to 400f, desk.spot)
    }

    @Test
    fun shouldLandAtOnceWithoutAnimations() {
        val desk = Desk(isAnimated = false)

        desk.dock.touch(DOWN, RIGHT, 400f)
        desk.dock.touch(MOVE, 300f, 250f)
        desk.dock.touch(UP, 300f, 250f)

        assertFalse(desk.dock.isBusy)
        assertEquals(LEFT to 250f, desk.spot)
    }

    @Test
    fun shouldStayWhereItIsCaughtUntilItIsLetGo() {
        flickLeft()
        desk.advance(frames = 15)
        val (x, y) = desk.spot
        assertTrue(dock.takes(DOWN, dx = 20f, dy = -20f))

        dock.touch(DOWN, x, y)
        desk.advance(frames = 10)
        assertEquals(x to y, desk.spot)
        assertFalse(dock.touch(UP, x, y))
        desk.advance(frames = 200)

        assertEquals(LEFT to 400f, desk.spot)
    }

    @Test
    fun shouldOnlyBeTakenOutOfTheAirWhereItIs() {
        flickLeft()
        desk.advance(frames = 15)

        assertFalse(dock.takes(DOWN, dx = 60f, dy = 0f))
        assertFalse(dock.takes(MOVE, dx = 0f, dy = 0f))
    }

    @Test
    fun shouldTakeATouchJustBeforeTheLandingAsATap() {
        flickLeft()
        while (desk.bubbleX !in LEFT - NEAR_DOCK..LEFT + NEAR_DOCK) desk.advance(frames = 1)
        assertNotNull(desk.drag.flight)

        dock.touch(DOWN, LEFT, 400f)

        assertTrue(dock.touch(UP, LEFT, 400f))
        assertEquals(LEFT to 400f, desk.spot)
    }

    @Test
    fun shouldGoBackWhenTheDragIsCancelled() {
        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, 300f, 250f)

        dock.touch(CANCEL, 300f, 250f)
        desk.advance(frames = 200)

        assertEquals(RIGHT to 400f, desk.spot)
    }

    @Test
    fun shouldGoIntoTheXThatAppearsWhenTheFingerIsStill() {
        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, 480f, 690f)
        desk.holdStill()
        assertEquals(500f to 700f, desk.spot)

        dock.touch(UP, 480f, 690f)

        assertTrue(desk.isGone)
    }

    @Test
    fun shouldOnlyFallIntoTheXWhenThatIsShown() {
        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, RIGHT - 100, 500f)
        dock.touch(UP, RIGHT - 100, 500f, speedY = 2_000f)
        assertFalse(desk.isGone)
        desk.advance(frames = 300)

        dock.touch(DOWN, RIGHT, desk.bubbleY)
        desk.holdStill()
        dock.touch(MOVE, RIGHT, desk.bubbleY + 60)
        dock.touch(UP, RIGHT, desk.bubbleY, speedY = 2_000f)

        assertTrue(desk.isGone)
    }

    @Test
    fun shouldPullOutOfTheXAgain() {
        dock.touch(DOWN, RIGHT, 400f)
        desk.holdStill()
        dock.touch(MOVE, 500f, 700f)
        assertTrue(desk.drag.isCaptured)

        dock.touch(MOVE, 500f, 600f)
        dock.touch(UP, 500f, 600f)

        assertFalse(desk.isGone)
    }

    @Test
    fun shouldWaitForTheFingerToBeStillAgain() {
        dock.touch(DOWN, RIGHT, 400f)
        assertTrue(desk.awaitsHold)

        dock.touch(UP, RIGHT, 400f)

        assertFalse(desk.awaitsHold)
    }

    @Test
    fun shouldKeepItsEdgeAndHeightWhenTheAreaChanges() {
        desk.width = 1_600f
        desk.height = 1_200f

        dock.reposition()

        assertEquals(1_573f to 600f, desk.spot)
    }

    @Test
    fun shouldDockAtOnceWhenTheAreaChangesInFlight() {
        flickLeft()
        desk.advance(frames = 10)
        desk.height = 600f

        dock.reposition()

        assertNull(desk.drag.flight)
        assertFalse(dock.isBusy)
        assertEquals(LEFT to 300f, desk.spot)
    }

    @Test
    fun shouldFlyOffATextFieldAndBackWhenThatIsGone() {
        desk.taken = listOf(StagePart(0f, 380f, 1_000f, 430f))
        dock.makeWay()
        desk.advance(frames = 200)
        assertEquals(RIGHT to 380f - DOCK_INSET, desk.spot)

        desk.taken = emptyList()
        dock.makeWay()
        desk.advance(frames = 200)
        assertEquals(RIGHT to 400f, desk.spot)
    }

    @Test
    fun shouldStayBesideATextFieldThatDoesNotReachItsEdge() {
        desk.taken = listOf(StagePart(200f, 380f, 800f, 430f))

        dock.makeWay()

        assertFalse(dock.isBusy)
        assertEquals(RIGHT to 400f, desk.spot)
    }

    @Test
    fun shouldLandAboveATextFieldAtTheBottom() {
        desk.taken = listOf(StagePart(0f, 700f, 1_000f, 800f))

        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, 300f, 760f)
        dock.touch(UP, 300f, 760f)
        desk.advance(frames = 300)

        assertEquals(LEFT to 700f - DOCK_INSET, desk.spot)
    }

    @Test
    fun shouldFindTheClosestPlaceThatNothingTakes() {
        desk.taken = listOf(
            StagePart(0f, 360f, 1_000f, 420f),
            StagePart(0f, 250f, 1_000f, 300f)
        )

        dock.reposition()

        assertEquals(RIGHT to 420f + DOCK_INSET, desk.spot)
    }

    @Test
    fun shouldLeaveTheBubbleWithTheFingerThatHasIt() {
        dock.touch(DOWN, RIGHT, 400f)
        dock.touch(MOVE, 300f, 250f)
        desk.taken = listOf(StagePart(0f, 200f, 1_000f, 300f))

        dock.makeWay()

        assertEquals(300f to 250f, desk.spot)
    }

    @Test
    fun shouldDockBesideTheOtherBubble() {
        desk.other = DockPlace(rightEdge = true, verticalPosition = 0.5f)

        dock.reposition()

        assertEquals(RIGHT to 400f + 2 * DOCK_INSET, desk.spot)
    }

    @Test
    fun shouldGoOnUnderTheFingerInTheAreaOfAnotherDisplay() {
        dock.touch(DOWN, RIGHT - 10, 400f)
        dock.touch(MOVE, RIGHT + 110, 300f)
        assertEquals(RIGHT + 120 to 300f, desk.spot)

        desk.width = 500f
        desk.height = 600f
        dock.changeArea(dx = -1_020f, dy = 50f)
        assertEquals(73f to 350f, desk.spot)
        dock.touch(MOVE, 100f, 350f)
        assertEquals(110f to 350f, desk.spot)
        dock.touch(UP, 100f, 350f)
        desk.advance(frames = 200)

        assertEquals(LEFT to 350f, desk.spot)
    }

    @Test
    fun shouldMoveTheXToTheDisplayThatTheBubbleIsDraggedTo() {
        dock.touch(DOWN, RIGHT, 400f)
        desk.holdStill()
        dock.touch(MOVE, RIGHT + 100, 400f)
        desk.width = 500f
        desk.height = 600f

        dock.changeArea(dx = -1_020f, dy = 0f)
        dock.touch(MOVE, 250f, 500f)
        dock.touch(UP, 250f, 500f)

        assertTrue(desk.isGone)
    }
}
