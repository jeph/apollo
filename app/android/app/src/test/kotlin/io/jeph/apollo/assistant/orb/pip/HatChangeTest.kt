package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_HEADROOM
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_REACH
import io.jeph.apollo.assistant.orb.pip.hat.HatFrame
import io.jeph.apollo.assistant.orb.pip.hat.HatPose
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.pip.hat.Point
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.BUBBLE_RADIUS
import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HatChangeTest {
    private val clocks = mutableMapOf<PipMotion, Long>()
    private val spots = mutableMapOf<PipMotion, OrbPlace>()

    @Test
    fun shouldChangeHatsInEveryWaySoonerOrLater() {
        val pip = pip()

        val seen = List(60) {
            pip.changeHats(PipHat.FEZ.fit)
            pip.idle.hatChange.move.also { pip.run(seconds = 2f) }
        }

        assertEquals(HatMove.entries.toSet(), seen.toSet())
    }

    @Test
    fun shouldTakeOffTheOldHatFirstAndKeepOnlyTheNewOne() {
        HatMove.entries.forEach { move ->
            val pip = pip().change(move)

            val start = pip.oldHat?.isShown to pip.hat?.isShown
            pip.run(move.seconds)
            pip.step()

            assertEquals("$move", true to false, start)
            assertEquals("$move", null to HatPose.WORN, pip.oldHat to pip.hat?.motion?.pose)
        }
    }

    @Test
    fun shouldEndEveryMoveWithoutAJump() {
        HatMove.entries.forEach { move ->
            val pip = pip().change(move)
            while (pip.idle.hatChange.isPlaying) {
                val before = pip.pose()
                pip.step()
                if (pip.idle.hatChange.isPlaying) continue
                val jumps = before.zip(pip.pose()) { a, b -> abs(a - b) }
                assertTrue("$move jumped by $jumps", jumps.max() < 0.02f)
            }
        }
    }

    @Test
    fun shouldOnlyChangeHatsVisiblyWhenNothingElseGoesOn() {
        val occasions = mapOf<String, PipMotion.() -> Unit>(
            "at rest" to {},
            "working" to { mood = OrbMood.WORKING },
            "news" to { mood = OrbMood.UNREAD },
            "call" to { live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false) },
            "open assistant" to { edge = null }
        )

        val shown = occasions.filterValues { occasion ->
            pip().apply(occasion).apply { step() }.changeHats(PipHat.FEZ.fit)
        }.keys

        assertEquals(setOf("at rest"), shown)
        assertFalse("in Battery Saver", pip().apply { step(rolling = false) }.changeHats(null))
        assertFalse("without animations", pip().apply { jumpToMood() }.changeHats(null))
    }

    @Test
    fun shouldChangeHatsOnceItIsOverTheStartThatWokeItAndSleepAgainMuchLater() {
        val pip = pip(Bedtime(awake = 1, sleepy = 0)).apply { run(seconds = 80f) }
        val whileAsleep = pip.changeHats(PipHat.FEZ.fit)

        pip.isTouched = true
        pip.step()
        val start = pip.record(seconds = 2f) { it.isPerforming }.takeWhile { it }
        val onceAwake = pip.changeHats(PipHat.FEZ.fit)
        val sleptSoon = pip.record(seconds = 55f) { it.idle.isAsleep }.any { it }
        pip.run(seconds = 10f)

        assertEquals(false to true, whileAsleep to onceAwake)
        assertEquals(1.5f, start.size * FRAME / 1_000f, 0.05f)
        assertEquals(false to true, sleptSoon to pip.idle.isAsleep)
    }

    @Test
    fun shouldHaveNoTimeForAnotherHatWhileItThinksOrIsInACall() {
        val occasions = mapOf<String, PipMotion.() -> Unit>(
            "at rest" to {},
            "news" to { mood = OrbMood.UNREAD },
            "working" to { mood = OrbMood.WORKING },
            "working with news" to { mood = OrbMood.WORKING_UNREAD },
            "call" to { live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false) }
        )

        val hasTime = occasions.filterValues { occasion ->
            !pip().apply(occasion).apply { run(seconds = 3f) }.isPerforming
        }.keys

        assertEquals(setOf("at rest", "news"), hasTime)
    }

    @Test
    fun shouldHaveTimeForAnotherHatOnlyOnceItsHandsAreBackFromThinking() {
        val pip = pip().apply { mood = OrbMood.WORKING }
        pip.run(seconds = 3f)

        pip.mood = OrbMood.RESTING
        val before = pip.isPerforming
        while (pip.isPerforming) pip.step()

        assertEquals(true to 0f, before to pip.work)
    }

    @Test
    fun shouldFinishItsWaveAndTakeTheHandDownBeforeItChangesHatsAndWavesAgain() {
        HatMove.entries.forEach { move ->
            val pip = pip().apply { mood = OrbMood.UNREAD }
            pip.run(seconds = 0.9f)

            pip.getReadyForHat()
            val wave = pip.record(seconds = 0.4f) { it.inner.y }
            while (pip.isPerforming) pip.step()
            val lowered = pip.inner.y
            pip.change(move)
            val cheer = pip.record(move.seconds) { it.cheer }
            val raised = pip.record(seconds = 1f) { it.inner.y }.last()

            assertTrue("$move cut the wave at ${wave.min()}", wave.min() > 0.4f)
            assertEquals("$move", PipPose.REST.inner.turned.y, lowered, 0.001f)
            assertEquals("$move", 1f, cheer.min(), 0f)
            assertTrue("$move left the hand at $raised", raised > 0.4f)
        }
    }

    @Test
    fun shouldTakeTheHandDownAndUpAroundAChangeOfHatsWithoutAJump() {
        HatMove.entries.forEach { move ->
            val pip = pip().apply { mood = OrbMood.UNREAD }
            pip.run(seconds = 3f)
            pip.getReadyForHat()
            val heights = mutableListOf(pip.inner.y)
            while (pip.isPerforming) heights += pip.record(seconds = 0.02f) { it.inner.y }
            pip.change(move)
            heights += pip.inner.y
            pip.run(move.seconds)
            heights += pip.inner.y
            heights += pip.record(seconds = 1f) { it.inner.y }

            val jump = heights.zipWithNext { a, b -> abs(a - b) }.max()
            assertTrue("$move jumped by $jump", jump < 0.1f)
        }
    }

    @Test
    fun shouldRaiseItsHandAgainWhenNoOtherHatComes() {
        val pip = pip().apply { mood = OrbMood.UNREAD }
        pip.run(seconds = 3f)

        pip.getReadyForHat()
        val lowest = pip.record(seconds = 2f) { it.inner.y }.min()
        pip.run(seconds = 2f)

        assertTrue("lowered to $lowest", lowest < -0.3f)
        assertTrue("raised to ${pip.inner.y}", pip.inner.y > 0.4f)
    }

    @Test
    fun shouldTurnTheHandBackUpWhenHermesStartsToWorkOrTheAssistantOpensMeanwhile() {
        val interruptions = listOf<PipMotion.() -> Unit>(
            { mood = OrbMood.WORKING_UNREAD },
            { edge = null }
        )

        interruptions.forEach { interrupt ->
            val pip = pip().apply { mood = OrbMood.UNREAD }
            pip.run(seconds = 3f)
            pip.getReadyForHat()
            pip.run(seconds = 0.1f)

            pip.interrupt()
            val heights = pip.record(seconds = 2f) { it.inner.y }

            assertTrue("lowered to ${heights.min()}", heights.min() > 0f)
            assertTrue("raised to ${heights.last()}", heights.last() > 0.4f)
        }
    }

    @Test
    fun shouldChangeHatsWithItsHandUpInBatterySaver() {
        val pip = pip().apply { mood = OrbMood.UNREAD }
        repeat(frames(3f)) { pip.step(rolling = false) }

        assertEquals(false to true, pip.isPerforming to pip.isReadyForHat)
    }

    @Test
    fun shouldWakeUpAndChangeHatsWithoutAJump() {
        HatMove.entries.forEach { move ->
            val pip = pip(Bedtime(awake = 1, sleepy = 0)).apply { run(seconds = 80f) }
            pip.isTouched = true
            pip.step()
            while (pip.isPerforming) pip.step()
            val before = pip.pose()

            pip.change(move)

            val jumps = before.zip(pip.pose()) { a, b -> abs(a - b) }.take(7)
            assertTrue("$move jumped by $jumps", jumps.max() < 0.02f)
        }
    }

    @Test
    fun shouldFinishTheMoveBeforeItFallsAsleep() {
        val pip = pip(Bedtime(awake = 1, sleepy = 0)).apply { run(seconds = 58.5f) }
        pip.change(HatMove.TOSS)

        val sleptMeanwhile = pip.record(seconds = 1.4f) { it.idle.isAsleep }.any { it }
        pip.run(seconds = 10f)

        assertEquals(false to true, sleptMeanwhile to pip.idle.isAsleep)
    }

    @Test
    fun shouldEndAtOnceWhenTheAssistantOpensOrAnotherHatIsChosen() {
        val interruptions = listOf<PipMotion.() -> Unit>(
            { edge = null },
            { hat = WornHat(PipHat.CROWN.fit) },
            { jumpToMood() }
        )

        interruptions.forEach { interrupt ->
            val pip = pip().change(HatMove.TWIRL).apply { run(seconds = 0.4f) }
            pip.interrupt()
            pip.step()

            assertEquals(null to 0f, pip.oldHat to pip.spin)
            assertEquals(HatPose.WORN, pip.hat?.motion?.pose)
        }
    }

    @Test
    fun shouldNotGoOnWhereItWasAfterTheDeviceWasPutAway() {
        val pip = pip().change(HatMove.TOSS).apply { run(seconds = 0.4f) }

        pip.step(elapsed = 60_000)

        assertFalse(pip.idle.hatChange.isPlaying)
        assertEquals(HatPose.WORN, pip.hat?.motion?.pose)
    }

    @Test
    fun shouldShowTheWholeMoveOnADeviceThatIsBusyAtFirst() {
        HatMove.entries.forEach { move ->
            val pip = pip().change(move, firstFrameAfter = 900)

            val pose = requireNotNull(pip.oldHat).motion.pose
            assertEquals("$move", 0f, abs(pose.x) + abs(pose.y) + abs(pose.roll), 0f)
            assertEquals("$move", listOf(1f, 1f, 1f), listOf(pose.size, pose.wide, pose.tall))
        }
    }

    @Test
    fun shouldWaitUntilItHasLandedAndSettledAtTheOtherEdge() {
        val pip = pip()
        val before = pip.isPerforming

        val moving = pip.record(seconds = 0.3f) {
            it.drag(x = 20f)
            it.isPerforming
        }.drop(1)
        pip.edge = OrbEdge.LEFT
        pip.step()
        val landed = pip.isPerforming
        while (pip.isPerforming) pip.step()

        assertEquals(listOf(false, true), listOf(before, landed))
        assertTrue(moving.all { it })
        assertEquals(-1f, pip.inward, 0f)
        assertTrue(pip.changeHats(PipHat.FEZ.fit))
    }

    @Test
    fun shouldFinishTheMoveWhileItIsDraggedAndThrownToTheOtherEdge() {
        HatMove.entries.forEach { move ->
            val still = pip().change(move)
            val thrown = pip().change(move)
            repeat(frames(move.seconds)) { frame ->
                still.step()
                thrown.drag(x = if (frame < 40) -25f else 0f, y = if (frame < 20) 10f else 0f)
                if (frame == 25) thrown.edge = OrbEdge.LEFT
                thrown.step()
                assertEquals("$move in frame $frame", still.spin, thrown.spin, 0f)
                assertEquals("$move in frame $frame", 1f, thrown.inward, 0f)
                assertEquals(still.oldHat?.isShown, thrown.oldHat?.isShown)
            }
            thrown.run(seconds = 2f)

            assertEquals("$move", -1f, thrown.inward, 0f)
            assertEquals("$move", HatPose.WORN, thrown.hat?.motion?.pose)
        }
    }

    @Test
    fun shouldLeaveAHatInTheAirBehindWhilePipIsDraggedButNotOneOnHisHead() {
        val lifts = listOf(0.35f, 1.2f).map { seconds ->
            val still = pip().change(HatMove.TOSS).apply { run(seconds) }
            val dragged = pip().change(HatMove.TOSS).apply { run(seconds) }
            repeat(4) {
                still.step()
                dragged.drag(x = 30f)
                dragged.step()
            }
            val hats = listOf(still, dragged).map { if (seconds < 0.5f) it.oldHat else it.hat }
            hats.map { requireNotNull(it).motion.pose.x }.let { (x, trailing) -> trailing - x }
        }

        assertTrue("in the air by ${lifts.first()}", lifts.first() < -0.05f)
        assertEquals(0f, lifts.last(), 0f)
    }

    @Test
    fun shouldMirrorTheMoveAtTheOtherEdge() {
        HatMove.entries.forEach { move ->
            val (left, right) = OrbEdge.entries.map { edge ->
                pip(edge = edge).change(move)
                    .record(move.seconds) { listOf(it.spin, it.lean, it.oldHat.x) }.flatten()
            }

            assertEquals("$move", 0f, left.zip(right) { a, b -> abs(a + b) }.max(), 0f)
            assertTrue("$move", right.any { abs(it) > 0.1f } || move == HatMove.POP)
        }
    }

    @Test
    fun shouldNeverBeCutOffByItsWindow() {
        val rooms = HatMove.entries.flatMap { move ->
            PipHat.entries.map { hat -> Triple(move, hat, roomFor(move, hat)) }
        }

        val cutOff = rooms.filter { (_, _, room) ->
            room.first > HAT_CHANGE_REACH || room.second > HAT_CHANGE_HEADROOM
        }

        assertEquals(emptyList<Any>(), cutOff)
    }

    /** How far this [hat] gets to a side and up, in dp, while it is taken off and put on. */
    private fun roomFor(move: HatMove, hat: PipHat): Pair<Float, Float> {
        val frame = HatFrame()
        val rooms = pip(hat = hat).change(move, old = hat).record(move.seconds) { pip ->
            pip.shownHats.map { worn ->
                frame.surround(worn.motion, hat.fit.glass)
                val side = maxOf(-frame.left, frame.right) * pip.widthOnScreen()
                side to pip.heightOnScreen(frame.high)
            }
        }.flatten()
        return rooms.maxOf { it.first } to rooms.maxOf { it.second }
    }

    @Test
    fun shouldNeverThrowAHatThatWouldFallApart() {
        val hats = listOf(PipHat.LINCOLN to PipHat.SANTA, PipHat.SANTA to PipHat.LINCOLN)

        val seen = hats.map { (old, new) ->
            val pip = pip(hat = new)
            List(60) {
                pip.changeHats(old.fit)
                pip.idle.hatChange.move.also { pip.run(seconds = 2f) }
            }.toSet()
        }

        assertEquals(List(2) { setOf(HatMove.TWIRL, HatMove.POP) }, seen)
    }

    @Test
    fun shouldNotPullFlapsAndBeardsOverTheFaceWhileTheHatIsSquashed() {
        listOf(HatMove.TWIRL, HatMove.POP).forEach { move ->
            val chin = pip().change(move).record(move.seconds) { pip ->
                pip.shownHats.map { it.motion.pose.heightOf(-0.6f) }
            }.flatten()

            assertEquals("$move", -0.6f, chin.max(), 0.001f)
        }
    }

    @Test
    fun shouldAlwaysCoverTheTopOfTheHeadWithAHatThatIsSquashedOnIt() {
        val top = PipHat.entries.associateWith { hat ->
            listOf(HatMove.TWIRL, HatMove.POP).minOf { move ->
                pip(hat = hat).change(move, old = hat).record(move.seconds) { pip ->
                    pip.shownHats.minOf { it.motion.pose.heightOf(1f) }
                }.min()
            }
        }

        assertEquals(emptyMap<PipHat, Float>(), top.filterValues { it < 0.999f })
    }

    private val PipMotion.shownHats
        get() = listOfNotNull(oldHat, hat).filter(WornHat::isShown)

    private fun HatPose.heightOf(y: Float) = Point(y = y).also(::apply).y

    private val WornHat?.x get() = this?.motion?.pose?.x ?: 0f

    private fun PipMotion.widthOnScreen() = (1 + PIP_WIDENING * squash) * PIP_SIZE * BUBBLE_RADIUS

    private fun PipMotion.heightOnScreen(high: Float) =
        (((high + 1) * (1 - squash) - 1) * PIP_SIZE + rise) * BUBBLE_RADIUS

    private fun PipMotion.pose() = listOf(squash, rise, lean, inner.x, inner.y, outer.x, outer.y) +
        requireNotNull(hat).motion.pose.let { listOf(it.x, it.y, it.wide, it.tall) }

    private fun pip(
        bedtime: Bedtime = Bedtime(awake = null),
        edge: OrbEdge = OrbEdge.RIGHT,
        hat: PipHat = PipHat.SANTA
    ) = PipMotion(Random(7), hat.fit).apply {
        idle.bedtime = bedtime
        this.edge = edge
        jumpToMood()
        run(seconds = 1f)
    }

    /** Starts this [move] and shows its first frame. */
    private fun PipMotion.change(
        move: HatMove,
        old: PipHat = PipHat.FEZ,
        firstFrameAfter: Long = FRAME
    ) = apply {
        assertTrue(changeHats(old.fit))
        idle.hatChange.start(move)
        step(elapsed = firstFrameAfter)
    }

    private fun PipMotion.drag(x: Float, y: Float = 0f) {
        val spot = spot
        spots[this] = spot.copy(centerX = spot.centerX + x, centerY = spot.centerY + y)
    }

    private val PipMotion.spot
        get() = spots[this] ?: OrbPlace(centerX = 0f, centerY = 0f, BUBBLE_DIAMETER.toFloat())

    private fun PipMotion.run(seconds: Float) = record(seconds) { }

    private fun <T> PipMotion.record(seconds: Float, value: (PipMotion) -> T) =
        List(frames(seconds)) {
            step()
            value(this)
        }

    private fun PipMotion.step(rolling: Boolean = true, elapsed: Long = FRAME) {
        val now = (clocks[this] ?: 0L) + elapsed
        clocks[this] = now
        advance(now, spot, rolling)
    }

    private fun frames(seconds: Float) = (seconds * 1_000 / FRAME).toInt()
}

private const val FRAME = 1_000L / MOVING_FRAME_RATE
