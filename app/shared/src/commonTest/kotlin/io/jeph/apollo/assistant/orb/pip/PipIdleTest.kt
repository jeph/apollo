package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.overlay.BUBBLE_RADIUS
import io.jeph.apollo.overlay.DOCK_INSET
import io.jeph.apollo.overlay.DOCK_REACH
import kotlin.math.abs
import kotlin.math.round
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PipIdleTest {
    private var now = 1_000L

    @Test
    fun shouldMakeAMoveEvery8To20Seconds() {
        val pip = pip(Bedtime(awake = null))

        val pauses = pip.record(600) { it.idle.isPlaying }.pauses()

        assertTrue(pauses.size > 20 && pauses.all { it in 7.9f..20.1f }, "$pauses")
    }

    @Test
    fun shouldPlayEveryMoveOfAStageButNeverTheSameTwiceInARow() {
        val awake = pip(Bedtime(awake = null)).moves(seconds = 3_600)
        val sleepy = pip(Bedtime(awake = 0, sleepy = null)).moves(seconds = 3_600)

        val repeats = (awake.zipWithNext() + sleepy.zipWithNext())
            .filter { (before, after) -> before == after }
        val (sleepyOnes, calmOnes) = IdleMove.entries.partition { it.isSleepy }
        assertEquals(emptyList<Any>(), repeats)
        assertEquals(calmOnes.toSet() to sleepyOnes.toSet(), awake.toSet() to sleepy.toSet())
    }

    @Test
    fun shouldMakeCalmMovesThenSleepyOnesAndThenSleep() {
        val pip = pip(Bedtime(awake = 3, sleepy = 5))

        val awake = pip.moves(seconds = 179).map { it.isSleepy }
        pip.record(2)
        val sleepy = pip.moves(seconds = 298).map { it.isSleepy }
        pip.record(10)
        val asleep = pip.moves(seconds = 600)

        assertEquals(setOf(false) to setOf(true), awake.toSet() to sleepy.toSet())
        assertEquals(emptyList<IdleMove>(), asleep)
        assertTrue(pip.idle.isAsleep)
    }

    @Test
    fun shouldFallAsleepWithoutBeingSleepyFirst() {
        val pip = pip(Bedtime(awake = 2, sleepy = 0))

        val moves = pip.moves(seconds = 119)
        pip.record(10)

        assertTrue(moves.isNotEmpty() && moves.none { it.isSleepy })
        assertTrue(pip.idle.isAsleep)
    }

    @Test
    fun shouldSleepOnWhenItsHatChanges() {
        val pip = sleepingPip()

        pip.hat = WornHat(PipHat.CROWN.fit)
        pip.record(1)

        assertTrue(pip.idle.isAsleep)
    }

    @Test
    fun shouldSleepWithItsEyesShutAndZs() {
        val pip = sleepingPip()

        val eyes = pip.record(20) { it.idle[IdlePart.DOZE_INNER] to it.idle[IdlePart.DOZE_OUTER] }
        val dreams = pip.record(20) { it.idle.whole(IdlePart.DREAM_ONE) }
        val rates = pip.record(20) { it.frameRate }

        assertEquals(setOf(1f to 1f), eyes.toSet())
        assertTrue(dreams.max() > 0.9f && dreams.min() < 0.1f, "z's at ${dreams.max()}")
        assertEquals(setOf(15), rates.toSet())
    }

    @Test
    fun shouldShutItsEyesSlowly() {
        val pip = pip(Bedtime(awake = 1, sleepy = 0))
        while (!pip.idle.isAsleep) pip.step()

        val shut = pip.record(6) { it.idle[IdlePart.DOZE_INNER] }

        assertTrue(shut[FRAMES] < 0.5f, "shut by ${shut[FRAMES]}")
        assertEquals(1f, shut.last(), 0.01f)
    }

    @Test
    fun shouldWakeUpWithAStartWhenItIsTouchedOrMoved() {
        val disturbances = listOf<PipMotion.() -> Unit>(
            { isTouched = true },
            { repeat(5) { step(spot = OrbPlace(100f + 40 * it, 0f, 100f)) } }
        )

        val reactions = disturbances.map { disturb ->
            sleepingPip().run {
                val hand = outer.y
                disturb()
                val frames = record(2) { it.outer.y to it.blink }
                val blinks = frames.map { it.second }.zipWithNext()
                    .count { (before, after) -> before == 0f && after > 0f }
                Triple(
                    frames.maxOf { it.first } > hand + 0.15f,
                    idle[IdlePart.DOZE_INNER],
                    blinks >= 2
                )
            }
        }

        assertEquals(List(2) { Triple(true, 0f, true) }, reactions)
    }

    @Test
    fun shouldRestAfterItWasWokenBeforeItMovesAgain() {
        val pip = sleepingPip()

        val moves = List(20) {
            pip.isTouched = true
            pip.moves(seconds = 7).also { pip.record(80) }
        }

        assertTrue(moves.all { it.isEmpty() })
    }

    @Test
    fun shouldOnlyGaspWhenItIsWokenWithAStart() {
        val touched = sleepingPip().apply { isTouched = true }.widestGasp()
        val withNews = sleepingPip().apply { mood = OrbMood.UNREAD }.widestGasp()
        val awake = pip().apply { isTouched = true }.widestGasp()

        assertEquals(listOf(1f, 0f, 0f), listOf(touched, withNews, awake))
    }

    @Test
    fun shouldWakeUpToWhateverHappens() {
        val events = listOf<PipMotion.() -> Unit>(
            { mood = OrbMood.WORKING },
            { mood = OrbMood.UNREAD },
            { live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false) }
        )

        val woken = events.map { happen ->
            sleepingPip().apply(happen).run {
                record(2)
                Triple(idle.isAsleep, idle[IdlePart.DOZE_INNER], idle.dreaming)
            }
        }

        assertEquals(List(3) { Triple(false, 0f, 0f) }, woken)
    }

    @Test
    fun shouldOnlyGetSleepyOnceNothingHasGoneOnForLongEnough() {
        val events = listOf<PipMotion.() -> Unit>(
            { mood = OrbMood.WORKING },
            { mood = OrbMood.UNREAD },
            { live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false) }
        )

        val asleep = events.map { happen ->
            pip(Bedtime(awake = 1, sleepy = 0)).apply(happen).run {
                val during = record(600) { it.idle.isAsleep }
                mood = OrbMood.RESTING
                live = null
                val soonAfter = record(58) { it.idle.isAsleep }
                record(12)
                Triple(true in during, true in soonAfter, idle.isAsleep)
            }
        }

        assertEquals(List(3) { Triple(false, false, true) }, asleep)
    }

    @Test
    fun shouldStartWithItsCalmMovesAgainAfterItWasWoken() {
        val pip = pip(Bedtime(awake = 2, sleepy = 1))
        pip.record(240)
        pip.isTouched = true

        val moves = pip.moves(seconds = 119)

        assertTrue(moves.isNotEmpty() && moves.none { it.isSleepy })
    }

    @Test
    fun shouldStayAwakeLongerWhenItIsTouchedBeforeItGetsSleepy() {
        val pip = pip(Bedtime(awake = 2, sleepy = null))
        pip.record(100)
        pip.isTouched = true

        val moves = pip.moves(seconds = 119)

        assertTrue(moves.isNotEmpty() && moves.none { it.isSleepy })
    }

    @Test
    fun shouldWakeUpWhenItMayNoLongerSleep() {
        val pip = sleepingPip()

        pip.idle.bedtime = Bedtime(awake = null)
        pip.record(1)

        assertEquals(false to 0f, pip.idle.isAsleep to pip.idle[IdlePart.DOZE_INNER])
    }

    @Test
    fun shouldBlendItsSleepIntoWhateverHappens() {
        val events = listOf<PipMotion.() -> Unit>(
            { isTouched = true },
            { mood = OrbMood.WORKING },
            { mood = OrbMood.UNREAD }
        )

        val steps = events.map { happen ->
            sleepingPip().apply(happen)
                .record(3) { listOf(it.inner.x, it.inner.y, it.outer.x, it.outer.y, it.lean) }
                .zipWithNext { one, next -> one.zip(next) { a, b -> abs(a - b) }.max() }
                .max()
        }

        assertTrue(steps.max() < 0.15f, "jumped by $steps")
    }

    @Test
    fun shouldBeWideAwakeAgainOnceSomethingHappened() {
        val pip = pip(Bedtime(awake = 3, sleepy = null))
        pip.moves(seconds = 400)
        pip.mood = OrbMood.UNREAD
        pip.moves(seconds = 5)
        pip.mood = OrbMood.RESTING

        val moves = pip.moves(seconds = 170)

        assertTrue(moves.isNotEmpty() && moves.none { it.isSleepy })
    }

    @Test
    fun shouldStartAfreshAfterTheDeviceWasPutAway() {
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

        assertTrue(leftovers.values.all { it < 0.002f }, "$leftovers")
    }

    @Test
    fun shouldBlendAMoveIntoWhateverHappensDuringIt() {
        val pip = pip(Bedtime(awake = null))
        pip.playUntilDone(IdleMove.BIG_STRETCH, seconds = 1.6f)
        pip.mood = OrbMood.WORKING

        val hands = pip.record(1) { listOf(it.inner.x, it.inner.y, it.outer.x, it.outer.y) }

        val steps = hands.zipWithNext { one, next -> one.zip(next) { a, b -> abs(a - b) }.max() }
        assertTrue(steps.max() < 0.15f, "jumped by ${steps.max()}")
        assertTrue(pip.inner.y < -0.5f, "hand at ${pip.inner.y}")
    }

    @Test
    fun shouldKeepItsHandsWithinItsWindowInEveryMove() {
        val pips = listOf(
            pip(Bedtime(awake = null)),
            pip(Bedtime(awake = 0, sleepy = null)),
            sleepingPip().apply { isTouched = true }
        )
        val hands = pips.flatMap { pip ->
            pip.record(3_600) {
                minOf(it.inner.x, it.outer.x) to maxOf(it.inner.y, it.outer.y) + it.rise
            }
        }

        val side = hands.minOf { it.first } - HAND
        val top = hands.maxOf { it.second } + HAND

        assertTrue(side > -DOCK_REACH.toFloat() / BUBBLE_RADIUS, "reached $side")
        assertTrue(top < DOCK_INSET.toFloat() / BUBBLE_RADIUS, "reached $top")
    }

    @Test
    fun shouldMoveTheSameWayWhenItFacesTheUserAndMirroredAtTheOtherEdge() {
        val leans = listOf(OrbEdge.RIGHT, OrbEdge.LEFT, null).map { edge ->
            val pip = pip(Bedtime(awake = null))
            pip.edge = edge
            pip.jumpToMood()
            pip.playUntilDone(IdleMove.TILT, seconds = 1f)
            pip.lean
        }

        assertEquals(listOf(0.26f, -0.26f, 0.26f), leans.map { round(it * 100) / 100 })
    }

    private fun pip(bedtime: Bedtime = Bedtime()) = PipMotion(Random(7)).apply {
        idle.bedtime = bedtime
        edge = OrbEdge.RIGHT
        jumpToMood()
    }

    private fun PipMotion.widestGasp() = record(1) { it.mouth[MouthShape.OH] }.max()

    private fun sleepingPip() = pip(Bedtime(awake = 1, sleepy = 0)).apply { record(80) }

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

    private fun PipMotion.step(rolling: Boolean = true, spot: OrbPlace? = null) {
        now += 1_000 / FRAMES
        advance(now, spot, rolling)
    }
}

private const val FRAMES = 50

/** The radius of a hand on a body that is turned. */
private const val HAND = 0.185f
