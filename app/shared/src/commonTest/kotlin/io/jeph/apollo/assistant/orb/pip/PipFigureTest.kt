package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.drawing.NotedPen
import io.jeph.apollo.drawing.NotedStudio
import io.jeph.apollo.drawing.Uniform
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class PipFigureTest {
    private val studio = NotedStudio()
    private val seat = OrbPlace(centerX = 100f, centerY = 100f, diameter = 60f)

    @Test
    fun `every value of the shaders is set before they draw`() {
        PipFigure(studio, PipHat.SANTA).draw()

        assertEquals(
            setOf("pip_back", "pip_front", "hat_santa_shade", "hat_santa_draw"),
            studio.programs.keys
        )
        val ofPip = PipUniform.entries.toSet<Uniform>()
        assertEquals(ofPip, studio.programs.getValue("pip_back").values.keys)
        assertEquals(ofPip, studio.programs.getValue("pip_front").values.keys)
        val ofHat = HatUniform.entries.toSet<Uniform>()
        assertEquals(ofHat, studio.programs.getValue("hat_santa_draw").values.keys)
        assertEquals(
            ofHat - setOf(HatUniform.GLASS, HatUniform.SHINE),
            studio.programs.getValue("hat_santa_shade").values.keys
        )
    }

    @Test
    fun `a bare head is a single picture`() {
        val pen = PipFigure(studio, hat = null).draw()

        assertEquals(listOf("pip_whole"), pen.shades.map { it.program })
        assertEquals(emptyList(), pen.shown)
    }

    @Test
    fun `the hat is between the head and the hands which only take a small part`() {
        val pen = PipFigure(studio, PipHat.CAP).draw()

        assertEquals(listOf("pip_back", "pip_front", "pip_front"), pen.shades.map { it.program })
        assertEquals(listOf("hat_cap_shade", "hat_cap_draw"), pen.shown)
        pen.shades.drop(1).forEach { assertEquals(0.28f * 60, it.right - it.left, 0.001f) }
    }

    @Test
    fun `a hat is only drawn again once it looks different or is lost`() {
        val pip = PipFigure(studio, PipHat.CAP)
        assertEquals(listOf("hat_cap_shade", "hat_cap_draw"), pip.draw().redrawn)
        assertEquals(emptyList(), pip.draw().redrawn)

        studio.pictures.getValue("hat_cap_draw").isLost = true
        assertEquals(listOf("hat_cap_draw"), pip.draw().redrawn)

        assertEquals(emptyList(), pip.draw(seat.copy(diameter = 50f)).redrawn)
        assertEquals(2, pip.draw(seat.copy(diameter = 61f)).redrawn.size)
    }

    @Test
    fun `the hat turns gray with him and back`() {
        val pip = PipFigure(studio, PipHat.CAP)
        pip.live = BubbleLook(LiveLook.RESTING, isHermesWorking = false, isOnHold = true)
        pip.jumpToMood()
        pip.draw()
        val matrix = assertNotNull(studio.pictures.getValue("hat_cap_draw").matrix)
        assertEquals(listOf(0f, 0f, 0f, 1f, 0f), matrix.takeLast(5))
        assertEquals(matrix.take(3), matrix.slice(5..7), "every colour is the same gray")

        pip.live = null
        pip.jumpToMood()
        pip.draw()
        assertNull(studio.pictures.getValue("hat_cap_draw").matrix)
    }

    private fun PipFigure.draw(place: OrbPlace = seat): NotedPen {
        val pen = NotedPen()
        draw(pen, place)
        assertEquals(0, pen.open)
        return pen
    }
}
