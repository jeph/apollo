package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_HEADROOM
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_REACH
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.pip.hat.headroom
import io.jeph.apollo.assistant.orb.pip.hat.reach
import kotlin.math.abs
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PipPopTest {
    private var now = 1_000L
    private val pip = PipMotion(Random(7)).apply {
        edge = OrbEdge.RIGHT
        jumpToMood()
    }
    private val pop get() = pip.idle.pop

    @Test
    fun shouldPopUpOutOfNothingABitTooBigAndEndAtItsUsualSize() {
        pop.start(PopMove.IN)

        val sizes = sizesFor(PopMove.IN.seconds + 0.1f)

        assertEquals(0f, sizes.first(), 0f)
        assertEquals(1.2f, sizes.max(), 0.01f)
        assertEquals(1f, sizes.last(), 0f)
        assertFalse(pop.isPlaying)
    }

    @Test
    fun shouldEndItsArrivalWithoutAJump() {
        pop.start(PopMove.IN)
        var before = pose()
        while (pop.isPlaying) {
            before = pose()
            step()
        }

        val jumps = before.zip(pose()) { a, b -> abs(a - b) }

        assertTrue("jumped by $jumps", jumps.max() < 0.02f)
    }

    @Test
    fun shouldShowItsWholeArrivalAfterALongTimeOffTheScreen() {
        step()
        pop.start(PopMove.IN)

        now += 60_000
        step()

        assertEquals(0f, pop.size, 0f)
        assertTrue(pop.isPlaying)
    }

    @Test
    fun shouldPopAwayAndStayGoneUntilItsWindowIs() {
        pop.start(PopMove.OUT)

        val sizes = sizesFor(PopMove.OUT.seconds + 1f)

        assertEquals(1f, sizes.first(), 0f)
        assertEquals(0f, sizes[(PopMove.OUT.seconds / STEP).toInt()], 0f)
        assertEquals(0f, sizes.last(), 0f)
    }

    @Test
    fun shouldBeBackAtItsUsualSizeOnceItsWindowIsGoneOrTheAssistantOpens() {
        val ends = mapOf<String, PipMotion.() -> Unit>(
            "window gone" to { settleLive() },
            "assistant opens" to { edge = null },
            "animations turned off" to { jumpToMood() }
        )

        val sizes = ends.mapValues { (_, end) ->
            pip.edge = OrbEdge.RIGHT
            pop.start(PopMove.OUT)
            sizesFor(PopMove.OUT.seconds)
            pip.end()
            pop.size
        }

        assertEquals(ends.mapValues { 1f }, sizes)
    }

    @Test
    fun shouldDrawEveryFrameAndKeepItsHatWhileItPops() {
        PopMove.entries.forEach { move ->
            pop.start(move)
            step()

            assertEquals("$move", MOVING_FRAME_RATE to true, pip.frameRate to pip.isPerforming)
        }
    }

    @Test
    fun shouldFitIntoItsWindowWithEveryHat() {
        pip.live = BubbleLook(LiveLook.RESTING, isHermesWorking = false)
        pop.start(PopMove.IN)
        val largest = sizesFor(PopMove.IN.seconds).max()

        val tooLarge = PipHat.entries.filter {
            it.reach * largest > HAT_CHANGE_REACH || it.headroom * largest > HAT_CHANGE_HEADROOM
        }

        assertEquals(emptyList<PipHat>(), tooLarge)
    }

    private fun sizesFor(seconds: Float) = List((seconds / STEP).toInt() + 1) {
        step()
        pop.size
    }

    private fun step() {
        now += (STEP * 1_000).toLong()
        pip.advance(now, spot = null, rolling = true)
    }

    private fun pose() = listOf(
        pop.size,
        pip.squash,
        pip.blink,
        pip.inner.x,
        pip.inner.y,
        pip.outer.x,
        pip.outer.y,
        pip.idle[IdlePart.JOY_INNER]
    )
}

private const val STEP = 0.02f
