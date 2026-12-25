package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.FRAME_RATE
import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private val DOCKED = OrbPlace(1_000f, 1_600f, 170f)

class OrbMotionTest {
    private val clocks = mutableMapOf<OrbMotion, Long>()

    @Test
    fun shouldBlendFromWorkingToSpeakingWithoutJumping() {
        val motion = OrbMotion()
        motion.mood = OrbMood.WORKING
        motion.jumpToMood()
        motion.mood = OrbMood.SPEAKING

        motion.run(100)

        assertEquals(0.5f, motion.working, 0.1f)
        assertEquals(0.5f, motion.speaking, 0.1f)
    }

    @Test
    fun shouldFinishBlendingIntoTheNewMoodWithinASecond() {
        val motion = OrbMotion()
        motion.mood = OrbMood.UNREAD

        motion.run(1_000)

        assertEquals(1f, motion.unread, 0.01f)
    }

    @Test
    fun shouldBlendTheSameAmountAtAnyFrameRate() {
        val slow = OrbMotion()
        val fast = OrbMotion()
        slow.mood = OrbMood.WORKING
        fast.mood = OrbMood.WORKING

        slow.run(200, frameMs = 40)
        fast.run(200, frameMs = 8)

        assertEquals(slow.working, fast.working, 0.001f)
    }

    @Test
    fun shouldShowTheWholeMoodAtOnceWithoutAnimation() {
        val motion = OrbMotion()
        motion.mood = OrbMood.WORKING

        motion.jumpToMood()

        assertEquals(1f, motion.working, 0f)
    }

    @Test
    fun shouldSwirlFasterWhileWorkingThanWhileResting() {
        val resting = OrbMotion()
        val working = OrbMotion()
        working.mood = OrbMood.WORKING
        val start = resting.swirl

        resting.run(1_000)
        working.run(1_000)

        assertTrue(working.swirl - start > 10 * (resting.swirl - start))
    }

    @Test
    fun shouldEaseTowardALouderVoice() {
        val motion = listening()
        val quiet = motion.heard
        motion.level = 1f

        motion.run(40)

        assertTrue(motion.heard in quiet + 0.1f..0.9f)
    }

    @Test
    fun shouldReachTheVoiceLevelShortlyAfterItChanges() {
        val motion = listening()
        motion.level = 1f

        motion.run(500)

        assertEquals(1f, motion.heard, 0.01f)
    }

    @Test
    fun shouldTreatLevelsAboveTheRangeAsTheLoudestVoice() {
        val motion = listening()
        motion.level = 3f

        motion.run(1_000)

        assertEquals(1f, motion.heard, 0.01f)
    }

    @Test
    fun shouldIgnoreTheVoiceLevelOutsideListening() {
        val motion = OrbMotion()
        motion.mood = OrbMood.SPEAKING
        motion.level = 1f

        motion.run(1_000)

        assertEquals(0f, motion.heard, 0f)
    }

    @Test
    fun shouldStandStillAfterAFewSecondsWithoutIdleMotion() {
        val motion = OrbMotion()

        motion.run(3_000)
        assertNotNull(motion.frameRate)

        motion.run(2_000)
        assertNull(motion.frameRate)
    }

    @Test
    fun shouldStandStillWithTheDropletFullyFormed() {
        val motion = OrbMotion()
        motion.mood = OrbMood.UNREAD

        motion.run(5_000)

        assertNull(motion.frameRate)
        assertEquals(1f, motion.unread, 0.001f)
    }

    @Test
    fun shouldMoveTheDropletAcrossAfterStandingStillOnTheOtherEdge() {
        val motion = OrbMotion()
        motion.mood = OrbMood.UNREAD
        motion.run(5_000)

        motion.mirrored = true
        motion.run(1_000)

        assertNotNull(motion.frameRate)
        assertEquals(-1f, motion.facing, 0.01f)
    }

    @Test
    fun shouldSlowToAStopInsteadOfFreezing() {
        val motion = OrbMotion()
        motion.run(3_800)
        val before = motion.time

        motion.run(200)

        assertTrue(motion.time - before in 0.001f..0.1f)
    }

    @Test
    fun shouldKeepMovingWhileWorking() {
        val motion = OrbMotion()
        motion.mood = OrbMood.WORKING

        motion.run(60_000)

        assertEquals(FRAME_RATE, motion.frameRate)
    }

    @Test
    fun shouldWakeForAnotherFewSecondsWhenTheMoodChanges() {
        val motion = OrbMotion()
        motion.run(5_000)

        motion.mood = OrbMood.UNREAD
        motion.run(3_000)

        assertEquals(FRAME_RATE, motion.frameRate)
    }

    @Test
    fun shouldDrawNoMoreThanItsFrameBudgetWhileItMovesForever() {
        val motion = OrbMotion(Random(7))
        motion.rolling = true
        var now = 0L
        var frames = 0
        while (now < 600_000) {
            motion.advance(now)
            now += 1_000L / requireNotNull(motion.frameRate)
            frames++
        }

        assertTrue(frames / 10 in 1_200..1_500)
    }

    @Test
    fun shouldNeverJumpWhileItMovesForever() {
        val motion = OrbMotion(Random(7))
        motion.rolling = true
        val shapes = List(30_000) {
            motion.run(20, spot = DOCKED)
            motion.sway to motion.liquid.tall
        }

        assertTrue(shapes.maxOf { abs(it.first) } > 0.5f)
        assertTrue(shapes.maxOf { it.second } > 0.1f)
        assertTrue(shapes.zipWithNext { a, b -> abs(b.first - a.first) }.max() < 0.08f)
        assertTrue(shapes.zipWithNext { a, b -> abs(b.second - a.second) }.max() < 0.02f)
    }

    @Test
    fun shouldNotStretchInsideTheSheet() {
        val motion = OrbMotion(Random(7))
        motion.rolling = true

        val tallest = (0 until 30_000).maxOf {
            motion.run(20, spot = null)
            motion.liquid.tall
        }

        assertEquals(0f, tallest, 0f)
    }

    @Test
    fun shouldLeaveTheIdleMovesOutWhileHermesWorks() {
        val motion = OrbMotion(Random(7))
        motion.rolling = true
        motion.mood = OrbMood.WORKING

        val widest = (0 until 3_000).maxOf {
            motion.run(20, spot = DOCKED)
            maxOf(abs(motion.sway), abs(motion.liquid.tall))
        }

        assertEquals(0f, widest, 0f)
    }

    @Test
    fun shouldStirItsColoursDuringAMove() {
        val motion = OrbMotion(Random(7))
        motion.rolling = true
        motion.run(5_000)
        val rolled = motion.flowIn(500)

        while (abs(motion.sway) < 0.3f) motion.run(20)

        assertTrue(motion.flowIn(500) > 1.5f * rolled)
    }

    @Test
    fun shouldComeToRestInTheMiddleOfAMoveWhenItStopsRolling() {
        val motion = OrbMotion(Random(7))
        motion.rolling = true
        while (abs(motion.sway) < 0.3f) motion.run(20)

        motion.rolling = false
        motion.run(1_500)

        assertNull(motion.frameRate)
    }

    @Test
    fun shouldWakeWhenDraggedAfterStandingStill() {
        val motion = OrbMotion()
        motion.run(10_000)
        assertNull(motion.frameRate)

        motion.advance(10_016, OrbPlace(0f, 0f, 100f))
        motion.advance(10_032, OrbPlace(20f, 0f, 100f))

        assertNotNull(motion.frameRate)
    }

    @Test
    fun shouldKeepRollingAtAReducedFrameRate() {
        val motion = OrbMotion()
        motion.rolling = true
        motion.run(5_000)
        val before = motion.flow

        motion.run(1_000)

        assertTrue(motion.flow > before)
        assertEquals(20, motion.frameRate)
    }

    @Test
    fun shouldComeToRestWhenItStopsRolling() {
        val motion = OrbMotion()
        motion.rolling = true
        motion.run(6_000)

        motion.rolling = false
        motion.run(1_000)

        assertNull(motion.frameRate)
    }

    @Test
    fun shouldHoldTheLiquidLevelWithoutAnimation() {
        val motion = OrbMotion(Random(7))
        motion.rolling = true
        while (abs(motion.sway) < 0.3f) motion.run(20)

        motion.jumpToMood()

        assertEquals(0f, motion.sway, 0f)
    }

    @Test
    fun shouldKeepMovingForTheDropletAfterTheBubbleItselfHasSettled() {
        val motion = OrbMotion()
        motion.droplet.working = true

        motion.run(60_000)

        assertEquals(FRAME_RATE, motion.frameRate)
    }

    @Test
    fun shouldStandStillAgainOnceTheDropletHasFallenIn() {
        val motion = OrbMotion()
        motion.droplet.working = true
        motion.run(10_000)

        motion.droplet.land()
        motion.droplet.working = false
        motion.run(3_000)

        assertNull(motion.frameRate)
    }

    @Test
    fun shouldTurnFullyGreyAndThenStandStillWhenMutedAtRest() {
        val motion = OrbMotion()
        motion.run(10_000)

        motion.muted = true
        assertNotNull(motion.frameRate)
        motion.run(5_000)

        assertEquals(1f, motion.grey, 0.001f)
        assertNull(motion.frameRate)
    }

    @Test
    fun shouldLeaveNothingOfALiveLookBehindWhenTheBubbleGoesAway() {
        val motion = OrbMotion()
        motion.muted = true
        motion.droplet.working = true
        motion.run(1_000)
        motion.droplet.land()
        motion.droplet.working = false
        motion.muted = false

        motion.settleLive()

        assertEquals(0f, motion.grey, 0f)
        assertFalse(motion.droplet.moving)
    }

    @Test
    fun shouldStayPreciseAfterDaysOfWorking() {
        val motion = OrbMotion()
        motion.mood = OrbMood.WORKING

        motion.run(4 * 24 * 3_600_000L, frameMs = 100)

        assertTrue(motion.time < 63f)
        assertTrue(motion.flow < 63f)
        assertTrue(motion.swirl < 6.3f)
    }

    @Test
    fun shouldContinueSmoothlyAfterALongPause() {
        val motion = OrbMotion()
        motion.advance(1_000)
        motion.mood = OrbMood.WORKING

        motion.advance(61_000)

        assertTrue(motion.working < 0.6f)
    }

    private fun OrbMotion.flowIn(durationMs: Long): Float {
        val before = flow
        run(durationMs)
        return flow - before
    }

    private fun listening() = OrbMotion().apply {
        mood = OrbMood.LISTENING
        jumpToMood()
    }

    private fun OrbMotion.run(durationMs: Long, frameMs: Long = 20, spot: OrbPlace? = null) {
        repeat((durationMs / frameMs).toInt()) {
            val now = clocks.getOrDefault(this, 0L) + frameMs
            clocks[this] = now
            advance(now, spot)
        }
    }
}
