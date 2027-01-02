package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.smooth
import io.jeph.apollo.drawing.Pen
import io.jeph.apollo.drawing.Studio
import io.jeph.apollo.drawing.faded
import io.jeph.apollo.drawing.saved
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin

/** Small stars that fly off a new hat. */
internal class HatStars(studio: Studio) {
    private val star = studio.path {
        for (corner in 0 until CORNERS) {
            val angle = corner * 2 * PI.toFloat() / CORNERS
            val reach = if (corner % 2 == 0) 1f else DENT
            val x = cos(angle) * reach
            val y = sin(angle) * reach
            if (corner == 0) moveTo(x, y) else lineTo(x, y)
        }
        close()
    }

    /** [way] goes from 0 to 1. */
    fun draw(pen: Pen, place: OrbPlace, way: Float) {
        val head = place.diameter / 2 * PIP_SIZE
        val distance = head * (NEAR + FLOWN * (1 - (1 - way).pow(3)))
        val opacity = 1 - smooth((way - FADES_FROM) / (1 - FADES_FROM))
        for (index in 0 until STARS) {
            val angle = PI.toFloat() * (LOWEST + (1 - 2 * LOWEST) * index / (STARS - 1))
            val size = head * (if (index % 2 == 0) LARGE else SMALL) * (1 - SHRINKING * way)
            pen.saved {
                translate(
                    place.centerX - cos(angle) * distance,
                    place.centerY - head * ABOVE - sin(angle) * distance
                )
                rotate(way * TURN + index * TURN)
                scale(size, size)
                shape(star, faded(COLORS[index % COLORS.size], opacity))
            }
        }
    }
}

private const val STARS = 9
private const val CORNERS = 8
private const val DENT = 0.28f
private const val FADES_FROM = 0.45f
private const val SHRINKING = 0.6f

/** In degrees. */
private const val TURN = 115f

/** The first and the last star go to the sides, this share of half a turn above the horizon. */
private const val LOWEST = 0.08f

// In radii of the head.
private const val NEAR = 1.1f
private const val FLOWN = 0.85f
private const val ABOVE = 0.35f
private const val LARGE = 0.18f
private const val SMALL = 0.11f
private val COLORS = intArrayOf(0xFFFFD166.toInt(), 0xFFFF8FD2.toInt(), 0xFF8FE3FF.toInt())
