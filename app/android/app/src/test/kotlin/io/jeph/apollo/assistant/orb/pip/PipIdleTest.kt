package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.overlay.BUBBLE_RADIUS
import io.jeph.apollo.overlay.DOCK_INSET
import io.jeph.apollo.overlay.DOCK_REACH
import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PipIdleTest {
    private var now = 1_000L

    @Test
    fun shouldMakeAMoveEvery8To20Seconds() {
        val pip = pip()

        val pauses = pip.record(600) { it.idle.isPlaying }.pauses()

        assertTrue("$pauses", pauses.size > 20 && pauses.all { it in 7.9f..20.1f })
    }

    @Test
    fun shouldNotRepeatACalmOrASleepyMoveRightAway() {
        val moves = pip().moves(seconds = 3_600)

        val repeats = moves.groupBy { it.isSleepy }.values.flatMap { kind ->
            kind.zipWithNext().filter { (before, after) -> before == after }
        }
        assertEquals(emptyList<Any>(), repeats)
        assertEquals(IdleMove.entries.toSet(), moves.toSet())
    }

    @Test
    fun shouldMixSleepyMovesInWithTheCalmOnesAfterThreeQuietMinutes() {
        val pip = pip()

        val before = pip.moves(seconds = 179).map { it.isSleepy }
        val after = pip.moves(seconds = 300).map { it.isSleepy }

        assertFalse(before.any { it })
        assertTrue("$after", after.zipWithNext().drop(1).all { (one, next) -> one != next })
    }

    @Test
    fun shouldBeWideAwakeAgainOnceSomethingHappened() {
        val pip = pip()
        pip.moves(seconds = 400)
        pip.mood = OrbMood.UNREAD
        pip.moves(seconds = 5)
        pip.mood = OrbMood.RESTING

        val moves = pip.moves(seconds = 170)

        assertTrue(moves.isNotEmpty() && moves.none { it.isSleepy })
    }

    @Test
    fun shouldStartAfreshAfterThePhoneWasPutAway() {
        val pip = pip()
        pip.moves(seconds = 170)
        now += 3_600_000

        val moves = pip.moves(seconds = 170)

        assertTrue(moves.isNotEmpty() && moves.none { it.isSleepy })
    }

    @Test
    fun shouldOnlyBreatheAndMoveWhileNothingGoesOn() {
        val busy = listOf<PipMotion.() -> Unit>(
            { mood = OrbMood.WORKING },
            { mood = OrbMood.UNREAD },
            { live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false) },
            { live = BubbleLook(LiveLook.RESTING, isHermesWorking = false, isMuted = true) }
        )

        val moved = busy.map { change ->
            pip().apply(change).run {
                record(3)
                record(60) { it.squash != 0f || it.idle.isPlaying }.any { it }
            }
        }

        assertEquals(busy.map { false }, moved)
    }

    @Test
    fun shouldComeToRestWithoutIdleMotion() {
        val pip = pip()
        while (!pip.idle.isPlaying) pip.step()
        pip.record(1)

        pip.record(3, rolling = false)

        assertEquals(0f, pip.squash, 0f)
        assertNull(pip.frameRate)
    }

    @Test
    fun shouldStartAndEndEveryMoveInItsUsualPose() {
        val leftovers = IdleMove.entries.associateWith { move ->
            listOf(0f, move.seconds).maxOf { seconds ->
                IdlePart.entries.minus(listOf(IdlePart.DREAM_ONE, IdlePart.DREAM_TWO))
                    .maxOf { abs(move.share(it, seconds)) }
            }
        }

        assertTrue("$leftovers", leftovers.values.all { it < 0.002f })
    }

    @Test
    fun shouldBlendAMoveIntoWhateverHappensDuringIt() {
        val pip = pip()
        pip.playUntilDone(IdleMove.BIG_STRETCH, seconds = 1.6f)
        pip.mood = OrbMood.WORKING

        val hands = pip.record(1) { listOf(it.inner.x, it.inner.y, it.outer.x, it.outer.y) }

        val steps = hands.zipWithNext { one, next -> one.zip(next) { a, b -> abs(a - b) }.max() }
        assertTrue("jumped by ${steps.max()}", steps.max() < 0.15f)
        assertTrue("hand at ${pip.inner.y}", pip.inner.y < -0.5f)
    }

    @Test
    fun shouldKeepItsHandsWithinItsWindowInEveryMove() {
        val pip = pip()
        val hands =
            pip.record(3_600) { minOf(it.inner.x, it.outer.x) to maxOf(it.inner.y, it.outer.y) }

        val side = hands.minOf { it.first } - HAND
        val top = hands.maxOf { it.second } + pip.rise + HAND

        assertTrue("reached $side", side > -DOCK_REACH.toFloat() / BUBBLE_RADIUS)
        assertTrue("reached $top", top < DOCK_INSET.toFloat() / BUBBLE_RADIUS)
    }

    @Test
    fun shouldMoveTheSameWayWhenItFacesTheUserAndMirroredAtTheOtherEdge() {
        val leans = listOf(OrbEdge.RIGHT, OrbEdge.LEFT, null).map { edge ->
            val pip = pip()
            pip.edge = edge
            pip.jumpToMood()
            pip.playUntilDone(IdleMove.TILT, seconds = 1f)
            pip.lean
        }

        assertEquals(listOf(0.26f, -0.26f, 0.26f), leans.map { "%.2f".format(it).toFloat() })
    }

    private fun pip() = PipMotion(Random(7)).apply {
        edge = OrbEdge.RIGHT
        jumpToMood()
    }

    private fun IdleMove.share(part: IdlePart, seconds: Float) =
        tracks.filter { part in it.parts }.fold(0f) { sum, track -> sum + track.curve.at(seconds) }

    /** Goes on to where this [move] has gone on for these [seconds]. */
    private fun PipMotion.playUntilDone(move: IdleMove, seconds: Float) {
        while (!idle.isPlaying || idle.move != move) step()
        repeat((seconds * FRAMES).toInt()) { step() }
    }

    private fun PipMotion.moves(seconds: Int): List<IdleMove> {
        var wasPlaying = idle.isPlaying
        return record(seconds) {
            val started = it.idle.isPlaying && !wasPlaying
            wasPlaying = it.idle.isPlaying
            it.idle.move.takeIf { started }
        }.filterNotNull()
    }

    private fun List<Boolean>.pauses(): List<Float> {
        val starts = indices.drop(1).filter { this[it] && !this[it - 1] }
        val ends = indices.drop(1).filter { !this[it] && this[it - 1] }
        return ends.zip(starts.drop(1)) { end, start -> (start - end) / FRAMES.toFloat() }
    }

    private fun PipMotion.record(seconds: Int, rolling: Boolean = true) =
        record(seconds, rolling) { }

    private fun <T> PipMotion.record(
        seconds: Int,
        rolling: Boolean = true,
        value: (PipMotion) -> T
    ) = List(seconds * FRAMES) {
        step(rolling)
        value(this)
    }

    private fun PipMotion.step(rolling: Boolean = true) {
        now += 1_000 / FRAMES
        advance(now, null, rolling)
    }
}

private const val FRAMES = 50

/** The radius of a hand on a body that is turned. */
private const val HAND = 0.185f
