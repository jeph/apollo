package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.drawing.Pen
import io.jeph.apollo.drawing.Studio
import io.jeph.apollo.drawing.degrees
import io.jeph.apollo.drawing.faded
import io.jeph.apollo.drawing.saved
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** Draws Pip's wand from the edge of his hand, and the stars that fly off it. */
internal class WandPainter(studio: Studio) {
    private val star = studio.star(tips = 5, size = STAR, dent = STAR_DENT)
    private val spark = studio.spark()
    private val stick =
        studio.linear(0f, STICK_WIDTH, 0f, -STICK_WIDTH, from = STICK_LIGHT, to = STICK_DARK)
    private val gold = studio.linear(STAR, 0f, -STAR, 0f, from = STAR_LIGHT, to = STAR_DARK)
    private val glow = studio.radial(GLOW, from = GLOW_COLOR, to = faded(GLOW_COLOR, opacity = 0f))

    fun draw(pen: Pen, place: OrbPlace, motion: PipMotion) {
        val radius = place.diameter / 2
        val wand = motion.wand
        pen.saved {
            translate(place.centerX, place.centerY - motion.rise * radius)
            scale(motion.inward * radius, -radius)
            if (wand.shown > 0f) {
                saved {
                    translate(motion.inner.x, motion.inner.y)
                    drawWand(wand)
                }
            }
            wand.sparks.forEach { drawSparks(it, wand.age(it)) }
        }
    }

    private fun Pen.drawWand(wand: PipWand) {
        rotate(degrees(wand.angle))
        translate(HAND, 0f)
        scale(wand.shown, wand.shown)
        val end = WAND_LENGTH - HAND
        val edge = STICK_WIDTH + STICK_LINE
        rectangle(0f, -edge, end, edge, STICK_EDGE)
        rectangle(0f, -STICK_WIDTH, end, STICK_WIDTH, stick)
        translate(end, 0f)
        circle(GLOW, glow)
        shape(star, STAR_EDGE, spread = STAR_EDGE_LINE)
        shape(star, gold, spread = STAR_LINE)
    }

    private fun Pen.drawSparks(sparks: Sparks, age: Float) {
        for (index in 0 until sparks.count) {
            val life = SPARKS_LAST - SHORTER_LIFE * vary(index, LIFE_STEP)
            val way = age / life
            if (way !in 0f..1f) continue
            val angle = PI.toFloat() * (FIRST + SPREAD * (index + HALF) / sparks.count)
            val flown = (1 - (1 - way) * (1 - way)) * if (index % 2 == 0) NEAR else FAR
            val size = SMALLEST + LARGER * vary(index, SIZE_STEP)
            val opacity = (FADING * (1 - way)).coerceAtMost(1f)
            saved {
                translate(
                    sparks.from.x + flown * cos(angle),
                    sparks.from.y + flown * sin(angle) - FALL * way * way
                )
                rotate(TURN * (index + way))
                val grown = size * sin(PI.toFloat() * (GROWN + (1 - GROWN) * way))
                scale(grown, grown)
                shape(spark, faded(COLORS[index % COLORS.size], opacity))
            }
        }
    }
}

/** Looks random, but is always the same for an [index]. */
private fun vary(index: Int, step: Float) = index * step % 1

private fun Studio.star(tips: Int, size: Float, dent: Float) = path {
    for (corner in 0 until 2 * tips) {
        val angle = corner * PI.toFloat() / tips
        val reach = if (corner % 2 == 0) size else size * dent
        val x = cos(angle) * reach
        val y = sin(angle) * reach
        if (corner == 0) moveTo(x, y) else lineTo(x, y)
    }
    close()
}

private fun Studio.spark() = path {
    moveTo(1f, 0f)
    quadTo(SPARK_DENT, SPARK_DENT, 0f, 1f)
    quadTo(-SPARK_DENT, SPARK_DENT, -1f, 0f)
    quadTo(-SPARK_DENT, -SPARK_DENT, 0f, -1f)
    quadTo(SPARK_DENT, -SPARK_DENT, 1f, 0f)
    close()
}

// In radii of the bubble.
private const val HAND = 0.2f
private const val STICK_WIDTH = 0.045f
private const val STICK_LINE = 0.018f
private const val STAR = 0.23f
private const val STAR_DENT = 0.52f
private const val STAR_LINE = 0.05f
private const val STAR_EDGE_LINE = 0.09f
private const val GLOW = 0.42f
private const val SPARK_DENT = 0.085f
private const val SMALLEST = 0.08f
private const val LARGER = 0.09f
private const val NEAR = 0.36f
private const val FAR = 0.6f
private const val FALL = 0.16f

// In half turns, away from Pip.
private const val FIRST = 0.44f
private const val SPREAD = 1.12f

/** In degrees. */
private const val TURN = 47f

private const val HALF = 0.5f
private const val FADING = 2.2f
private const val GROWN = 0.25f
private const val SHORTER_LIFE = 0.45f
private const val LIFE_STEP = 0.618f
private const val SIZE_STEP = 0.38f

private const val STICK_LIGHT = 0xFFFFEEFA.toInt()
private const val STICK_DARK = 0xFFD696E8.toInt()
private const val STICK_EDGE = 0xFF7A33BE.toInt()
private const val STAR_LIGHT = 0xFFFFF096.toInt()
private const val STAR_DARK = 0xFFFFBA3C.toInt()
private const val STAR_EDGE = 0xFFBE6E1E.toInt()
private const val GLOW_COLOR = 0xA0FFCE54.toInt()
private val COLORS =
    intArrayOf(0xFFFFCE54.toInt(), 0xFFFF96D7.toInt(), 0xFFFFCE54.toInt(), 0xFF78E1FF.toInt())
