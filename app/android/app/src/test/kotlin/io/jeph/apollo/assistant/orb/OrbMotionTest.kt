package io.jeph.apollo.assistant.orb

import io.jeph.apollo.overlay.FRAME_MS
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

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
        assertNotNull(motion.nextFrameMs)

        motion.run(2_000)
        assertNull(motion.nextFrameMs)
    }

    @Test
    fun shouldStandStillWithTheDropletFullyFormed() {
        val motion = OrbMotion()
        motion.mood = OrbMood.UNREAD

        motion.run(5_000)

        assertNull(motion.nextFrameMs)
        assertEquals(1f, motion.unread, 0.001f)
    }

    @Test
    fun shouldMoveTheDropletAcrossAfterStandingStillOnTheOtherEdge() {
        val motion = OrbMotion()
        motion.mood = OrbMood.UNREAD
        motion.run(5_000)

        motion.mirrored = true
        motion.run(1_000)

        assertNotNull(motion.nextFrameMs)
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

        assertEquals(FRAME_MS, motion.nextFrameMs)
    }

    @Test
    fun shouldWakeForAnotherFewSecondsWhenTheMoodChanges() {
        val motion = OrbMotion()
        motion.run(5_000)

        motion.mood = OrbMood.UNREAD
        motion.run(3_000)

        assertEquals(FRAME_MS, motion.nextFrameMs)
    }

    @Test
    fun shouldAskForNoFramesBetweenSloshes() {
        val motion = OrbMotion()
        motion.idle = OrbIdle.SLOSHING

        motion.run(5_000)

        assertTrue(requireNotNull(motion.nextFrameMs) > 5_000L)
    }

    @Test
    fun shouldSloshOnceItsPauseIsOver() {
        val motion = OrbMotion()
        motion.idle = OrbIdle.SLOSHING
        motion.run(5_000)
        val before = motion.flow

        motion.run(10_500)

        assertTrue(motion.flow - before > 0.2f)
        assertTrue(requireNotNull(motion.nextFrameMs) > 5_000L)
    }

    @Test
    fun shouldEaseInAndOutOfASlosh() {
        val motion = OrbMotion()
        motion.idle = OrbIdle.SLOSHING
        motion.run(12_400)
        val turns = List(200) {
            val before = motion.sway
            motion.run(20)
            abs(motion.sway - before)
        }

        assertTrue(turns.max() > 0.02f)
        assertTrue(turns.first() < 0.001f)
        assertTrue(turns.last() < 0.001f)
        assertTrue(turns.zipWithNext { a, b -> abs(b - a) }.max() < 0.01f)
    }

    @Test
    fun shouldWakeWhenDraggedAfterStandingStill() {
        val motion = OrbMotion()
        motion.run(10_000)
        assertNull(motion.nextFrameMs)

        motion.advance(10_016, OrbPlace(0f, 0f, 100f))
        motion.advance(10_032, OrbPlace(20f, 0f, 100f))

        assertNotNull(motion.nextFrameMs)
    }

    @Test
    fun shouldKeepRollingAtAReducedFrameRate() {
        val motion = OrbMotion()
        motion.idle = OrbIdle.ROLLING
        motion.run(8_000)
        val before = motion.flow

        motion.run(1_000)

        assertTrue(motion.flow > before)
        assertEquals(50L, motion.nextFrameMs)
    }

    @Test
    fun shouldComeToRestWhenItStopsRolling() {
        val motion = OrbMotion()
        motion.idle = OrbIdle.ROLLING
        motion.run(6_000)

        motion.idle = OrbIdle.STILL
        motion.run(1_000)

        assertNull(motion.nextFrameMs)
    }

    @Test
    fun shouldHoldTheLiquidLevelWithoutAnimation() {
        val motion = OrbMotion()
        motion.idle = OrbIdle.SLOSHING
        motion.run(13_000)
        assertTrue(abs(motion.sway) > 0.01f)

        motion.jumpToMood()

        assertEquals(0f, motion.sway, 0f)
    }

    @Test
    fun shouldKeepMovingForTheDropletAfterTheBubbleItselfHasSettled() {
        val motion = OrbMotion()
        motion.droplet.working = true

        motion.run(60_000)

        assertEquals(FRAME_MS, motion.nextFrameMs)
    }

    @Test
    fun shouldStandStillAgainOnceTheDropletHasFallenIn() {
        val motion = OrbMotion()
        motion.droplet.working = true
        motion.run(10_000)

        motion.droplet.land()
        motion.droplet.working = false
        motion.run(3_000)

        assertNull(motion.nextFrameMs)
    }

    @Test
    fun shouldTurnFullyGreyAndThenStandStillWhenMutedAtRest() {
        val motion = OrbMotion()
        motion.run(10_000)

        motion.muted = true
        assertNotNull(motion.nextFrameMs)
        motion.run(5_000)

        assertEquals(1f, motion.grey, 0.001f)
        assertNull(motion.nextFrameMs)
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

    private fun listening() = OrbMotion().apply {
        mood = OrbMood.LISTENING
        jumpToMood()
    }

    private fun OrbMotion.run(durationMs: Long, frameMs: Long = 20) {
        repeat((durationMs / frameMs).toInt()) {
            val now = clocks.getOrDefault(this, 0L) + frameMs
            clocks[this] = now
            advance(now)
        }
    }
}
