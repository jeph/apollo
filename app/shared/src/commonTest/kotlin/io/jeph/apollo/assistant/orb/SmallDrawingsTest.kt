package io.jeph.apollo.assistant.orb

import io.jeph.apollo.assistant.orb.pip.HatStars
import io.jeph.apollo.assistant.orb.pip.PipMotion
import io.jeph.apollo.assistant.orb.pip.WandPainter
import io.jeph.apollo.drawing.NotedPen
import io.jeph.apollo.drawing.NotedStudio
import io.jeph.apollo.drawing.degrees
import io.jeph.apollo.drawing.faded
import kotlin.math.PI
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SmallDrawingsTest {
    private val place = OrbPlace(centerX = 100f, centerY = 100f, diameter = 64f)

    @Test
    fun `a colour keeps its tone when its opacity changes`() {
        assertEquals(0x7FFFD166, faded(0xFFFFD166.toInt(), opacity = 0.5f))
        assertEquals(0xFFFFD166.toInt(), faded(0x00FFD166, opacity = 1f))
    }

    @Test
    fun `a half turn has 180 degrees`() {
        assertEquals(-180f, degrees(-PI.toFloat()))
    }

    @Test
    fun `the stars of a new hat fade away together`() {
        assertEquals(setOf(255), opacities { HatStars(NotedStudio()).draw(it, place, way = 0.2f) })
        val late = opacities { HatStars(NotedStudio()).draw(it, place, way = 0.8f) }
        assertTrue(late.single() in 1..254, "$late")
        assertEquals(setOf(0), opacities { HatStars(NotedStudio()).draw(it, place, way = 1f) })
    }

    @Test
    fun `the whole mute badge is as strong as it is told`() {
        assertEquals(
            setOf(127),
            opacities { MuteBadge(NotedStudio()).draw(it, place, strength = 0.5f) }
        )
    }

    @Test
    fun `a wand that is put away draws nothing`() {
        val motion = PipMotion()
        motion.live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false)
        assertEquals(0 to 0, drawWand(motion))

        motion.wand.cast()
        val steps = List(120) {
            motion.advance(now = it * 16L, spot = null, rolling = true)
            drawWand(motion)
        }

        assertEquals(3, steps.maxOf { it.second }, "gradients of the stick, the glow and the star")
        val edges = 2
        assertTrue(steps.any { it.first > edges }, "no sparks")
        motion.jumpToMood()
        assertEquals(0 to 0, drawWand(motion))
    }

    /** How many colours and gradients it takes. */
    private fun drawWand(motion: PipMotion): Pair<Int, Int> {
        val pen = NotedPen()
        WandPainter(NotedStudio()).draw(pen, place, motion)
        assertEquals(0, pen.open)
        return pen.colors.size to pen.gradients.size
    }

    private fun opacities(draw: (NotedPen) -> Unit): Set<Int> {
        val pen = NotedPen()
        draw(pen)
        assertEquals(0, pen.open)
        return pen.colors.map { it ushr 24 }.toSet()
    }
}
