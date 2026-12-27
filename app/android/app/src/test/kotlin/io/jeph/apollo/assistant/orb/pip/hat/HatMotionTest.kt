package io.jeph.apollo.assistant.orb.pip.hat

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.PipMotion
import io.jeph.apollo.overlay.FRAME_RATE
import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HatMotionTest {
    @Test
    fun shouldSitStillOnAHeadAtRest() {
        val restless = PipHat.entries.filter { hat ->
            val motion = HatMotion(hat.fit).apply { jump(HeadPose()) }
            val knots = motion.shape.knots.copyOf()
            motion.move(1_000) {}
            val drift = knots.zip(motion.shape.knots) { a, b -> abs(a - b) }.max()
            motion.moving || motion.lift > 0f || motion.lag.length > 0.001f || drift > 0.1f
        }

        assertEquals(emptyList<PipHat>(), restless)
    }

    @Test
    fun shouldTurnWithTheHead() {
        val hat = HatMotion(PipHat.TOPHAT.fit).apply { jump(HeadPose()) }
        val alreadyThere = HatMotion(PipHat.TOPHAT.fit).apply {
            jump(HeadPose().apply { yaw = -0.4f })
        }

        hat.move(2_000) { yaw = -0.4f }

        assertArrayEquals(alreadyThere.turn.columns, hat.turn.columns, 0.001f)
    }

    @Test
    fun shouldTrailBehindTheHeadAndThenComeToRest() {
        val hat = HatMotion(PipHat.NIGHTCAP.fit).apply { jump(HeadPose()) }

        hat.move(200) { x += 0.08f }
        assertTrue("trails by ${hat.lag.x}", hat.lag.x < -0.05f)
        assertTrue(hat.moving)

        hat.move(4_000) {}
        assertEquals(0f, hat.lag.length, 0.01f)
        assertFalse(hat.moving)
    }

    @Test
    fun shouldFlyUpWhenTheHeadStopsAndFallBackOnIt() {
        val hat = HatMotion(PipHat.TOPHAT.fit).apply { jump(HeadPose()) }
        hat.move(200) { y += 0.08f }

        hat.move(50) {}
        assertTrue("up by ${hat.lift}", hat.lift > 0.05f)

        hat.move(1_500) {}
        assertEquals(0f, hat.lift, 0f)
    }

    @Test
    fun shouldStopThePropellerSomeTimeAfterTheWind() {
        val hat = HatMotion(PipHat.PROPELLER.fit).apply { jump(HeadPose()) }
        hat.move(200) { x += 0.08f }
        val inTheWind = hat.spin

        hat.move(500) {}
        val afterwards = hat.spin
        hat.move(5_000) {}
        val stopped = hat.spin
        hat.move(500) {}

        assertTrue(inTheWind > 0f && afterwards > inTheWind)
        assertEquals(stopped, hat.spin, 0f)
        assertFalse(hat.moving)
    }

    @Test
    fun shouldStayWholeWhenPipIsThrownAroundOnASlowPhone() {
        val torn = PipHat.entries.filter { hat ->
            val random = Random(3)
            val motion = HatMotion(hat.fit).apply { jump(HeadPose()) }
            motion.move(10_000, frame = 100) {
                x += random.nextFloat() * 2.8f - 1.4f
                y += random.nextFloat() * 2.8f - 1.4f
                yaw = random.nextFloat() - 0.5f
                lean = random.nextFloat() - 0.5f
            }
            !motion.shape.knots.all { it in -3.2f..3.2f }
        }

        assertEquals(emptyList<PipHat>(), torn)
    }

    @Test
    fun shouldLetPipRestAsMuchAsWithoutAHat() {
        fun ratesOf(hat: PipHat?): List<Int> {
            val pip = PipMotion(Random(7), hat?.fit)
            return List(60_000 / 50) {
                pip.advance(it * 50L, OrbPlace(100f, 100f, 64f), rolling = false)
                pip.frameRate ?: FRAME_RATE
            }.drop(20 * 3)
        }
        val bare = ratesOf(null).average()

        val restless = PipHat.entries.associateWith { ratesOf(it).average() }
            .filterValues { it > bare * 1.25f }

        assertEquals("without a hat $bare", emptyMap<PipHat, Double>(), restless)
    }

    /** Moves the head by the same [step] for every frame of so many milliseconds. */
    private fun HatMotion.move(duration: Int, frame: Int = 16, step: HeadPose.() -> Unit) {
        val pose = poses.getOrPut(this) { HeadPose() }
        repeat(duration / frame) {
            pose.step()
            advance(pose, frame / 1000f)
        }
    }

    private val poses = mutableMapOf<HatMotion, HeadPose>()
}
