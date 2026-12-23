package io.jeph.apollo.assistant.orb

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OrbMotionTest {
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
    fun shouldSettleAfterAFewSecondsOfResting() {
        val motion = OrbMotion()

        motion.run(3_000)
        assertFalse(motion.settled)

        motion.run(2_000)
        assertTrue(motion.settled)
    }

    @Test
    fun shouldSettleWithTheDropletFullyFormed() {
        val motion = OrbMotion()
        motion.mood = OrbMood.UNREAD

        motion.run(5_000)

        assertTrue(motion.settled)
        assertEquals(1f, motion.unread, 0.001f)
    }

    @Test
    fun shouldMoveTheDropletAcrossAfterSettlingOnTheOtherEdge() {
        val motion = OrbMotion()
        motion.mood = OrbMood.UNREAD
        motion.run(5_000)

        motion.mirrored = true
        assertFalse(motion.settled)

        motion.run(1_000)
        assertEquals(-1f, motion.facing, 0.01f)
    }

    @Test
    fun shouldSlowToAStopInsteadOfFreezing() {
        val motion = OrbMotion()
        motion.run(3_800)
        val before = motion.time

        motion.run(200)

        assertTrue(motion.time - before in 0.001f..0.05f)
    }

    @Test
    fun shouldKeepMovingWhileWorking() {
        val motion = OrbMotion()
        motion.mood = OrbMood.WORKING

        motion.run(60_000)

        assertFalse(motion.settled)
    }

    @Test
    fun shouldWakeForAnotherFewSecondsWhenTheMoodChanges() {
        val motion = OrbMotion()
        motion.run(5_000)
        val settledTime = motion.time

        motion.mood = OrbMood.UNREAD
        motion.run(1_000)

        assertFalse(motion.settled)
        assertEquals(1f, motion.time - settledTime, 0.01f)
    }

    @Test
    fun shouldContinueSmoothlyAfterALongPause() {
        val motion = OrbMotion()
        motion.mood = OrbMood.WORKING

        motion.advance(60_000)

        assertTrue(motion.working < 0.5f)
    }

    private fun listening() = OrbMotion().apply {
        mood = OrbMood.LISTENING
        jumpToMood()
    }

    private fun OrbMotion.run(durationMs: Long, frameMs: Long = 20) =
        repeat((durationMs / frameMs).toInt()) { advance(frameMs) }
}
