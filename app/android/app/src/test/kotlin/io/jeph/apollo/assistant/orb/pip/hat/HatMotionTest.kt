package io.jeph.apollo.assistant.orb.pip.hat

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.PipMotion
import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HatMotionTest {
    private val spots = mutableMapOf<HatMotion, OrbPlace>()
    private val speeds = mutableMapOf<HatMotion, HeadSpeed>()

    @Test
    fun shouldTurnTogetherWithTheHead() {
        val hat = HatMotion(PipHat.TOPHAT.fit)
        val alreadyThere = HatMotion(PipHat.TOPHAT.fit).apply { jump(yaw = -0.4f, pitch = 0.1f) }

        hat.advance(yaw = -0.4f, pitch = 0.1f, HeadSpeed(), seconds = 0.016f)

        assertArrayEquals(alreadyThere.turn.columns, hat.turn.columns, 0f)
    }

    @Test
    fun shouldKeepAStiffHatStillOnAHeadThatIsDragged() {
        val hat = HatMotion(PipHat.TOPHAT.fit)
        val look = HatLook().apply { follow(hat) }

        hat.drag(200, x = 8f)

        assertFalse(hat.moving)
        assertFalse(look.follow(hat))
    }

    @Test
    fun shouldSwayGentlyBehindTheHeadAndSettleSoonAfterIt() {
        val hat = HatMotion(PipHat.NIGHTCAP.fit)
        val rest = hat.tip()

        hat.drag(300, x = 16f)
        val dragged = hat.tip()
        hat.drag(1_000, x = 0f)

        val trailed = rest.x - dragged.x
        assertTrue("trails by $trailed", trailed in 0.1f..0.6f)
        assertFalse(hat.moving)
        assertEquals(0f, rest.distanceTo(hat.tip()), 0f)
    }

    @Test
    fun shouldStopThePropellerSoonAfterTheWind() {
        val hat = HatMotion(PipHat.PROPELLER.fit)
        hat.drag(200, x = 8f)
        val inTheWind = hat.spin

        hat.drag(300, x = 0f)
        val afterwards = hat.spin
        hat.drag(1_500, x = 0f)

        assertTrue(inTheWind > 0f && afterwards > inTheWind)
        assertFalse(hat.moving)
    }

    @Test
    fun shouldNotStretchWhenPipIsThrownAroundOnASlowDevice() {
        val stretched = PipHat.entries.filter { hat ->
            val random = Random(3)
            val motion = HatMotion(hat.fit)
            val lengths = motion.lengths()
            List(100) {
                val throwX = random.nextFloat() * 240 - 120
                val throwY = random.nextFloat() * 240 - 120
                motion.drag(100, throwX, throwY, frame = 100)
                motion.lengths().zip(lengths) { now, before -> abs(now - before) }.maxOrNull() ?: 0f
            }.max() > 0.15f
        }

        assertEquals(emptyList<PipHat>(), stretched)
    }

    @Test
    fun shouldLetPipRestAsMuchAsWithoutAHat() {
        val bare = frames(null, live = null)

        val restless = PipHat.entries.filter { frames(it, live = null).size != bare.size }

        assertEquals(emptyList<PipHat>(), restless)
    }

    @Test
    fun shouldHardlyEverNeedANewPictureUntilPipIsDragged() {
        val call = BubbleLook(LiveLook.TALKING, isHermesWorking = false)

        val busy = PipHat.entries.filter { hat ->
            listOf(null, call).any { live -> frames(hat, live).count { it } > 60 }
        }

        assertEquals(emptyList<PipHat>(), busy)
    }

    /** For each frame in a minute, whether the hat looked different from before. */
    private fun frames(hat: PipHat?, live: BubbleLook?): List<Boolean> {
        val pip = PipMotion(Random(7), hat?.fit)
        val look = HatLook()
        val frames = mutableListOf<Boolean>()
        var now = 0L
        pip.live = live
        while (now < 60_000) {
            pip.voiceLevel = if (live == null) 0f else 0.5f + 0.4f * (now / 200 % 2)
            pip.advance(now, OrbPlace(100f, 100f, 64f), rolling = true)
            frames += pip.hat?.motion?.let(look::follow) ?: false
            now += 1_000L / requireNotNull(pip.frameRate)
        }
        return frames
    }

    /** Moves the head by [x] and [y] pixels to the right and up in every frame. */
    private fun HatMotion.drag(duration: Int, x: Float, y: Float = 0f, frame: Int = 16) {
        val speed = speeds.getOrPut(this) { HeadSpeed() }
        repeat(duration / frame) {
            val from = spots[this] ?: OrbPlace(0f, 0f, 208f).also { speed.follow(it, 0f) }
            val to = OrbPlace(from.centerX + x, from.centerY - y, from.diameter)
            spots[this] = to
            speed.follow(to, frame / 1000f)
            advance(yaw = 0f, pitch = 0f, speed, frame / 1000f)
        }
    }

    private fun HatMotion.tip() = knots().last()

    private fun HatMotion.knots() =
        shape.knots.take(9 * 4).chunked(4) { (x, y, z) -> Point(x, y, z) }

    private fun HatMotion.lengths() = knots().zipWithNext { a, b -> a.distanceTo(b) }

    private fun Point.distanceTo(other: Point) = length(x - other.x, y - other.y, z - other.z)
}
