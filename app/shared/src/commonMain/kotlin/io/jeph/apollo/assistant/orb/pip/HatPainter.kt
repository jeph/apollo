package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.pip.hat.HatFrame
import io.jeph.apollo.assistant.orb.pip.hat.HatLook
import io.jeph.apollo.assistant.orb.pip.hat.HatMotion
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.drawing.Blend
import io.jeph.apollo.drawing.Pen
import io.jeph.apollo.drawing.Program
import io.jeph.apollo.drawing.Studio
import io.jeph.apollo.drawing.saved
import kotlin.math.ceil

/**
 * Draws a hat and its shadow on Pip's skin. A hat takes much longer to draw than Pip, so this keeps
 * a picture of both and only draws them again once the hat looks different on the head.
 */
internal class HatPainter(studio: Studio, hat: PipHat) {
    private val glass = hat.fit.glass
    private val frame = HatFrame()
    private val shade = HatPicture(
        studio,
        studio.program("${hat.program}_shade"),
        HatFrame(left = -1f, right = 1f, low = -1f, high = 1f),
        detail = SHADE_DETAIL,
        Blend.MULTIPLIED
    )
    private val cover = HatPicture(
        studio,
        studio.program("${hat.program}_draw").apply {
            set(HatUniform.GLASS, glass)
            set(HatUniform.SHINE, if (hat.fit.shines) 1f else 0f)
        },
        frame,
        detail = 1f,
        Blend.OVER
    )
    private val look = HatLook()
    private var radius = 0f
    private var grey = 0f

    /** On a head of radius 1 around 0, which is [radius] pixels on the screen. */
    fun draw(pen: Pen, hat: HatMotion, radius: Float, grey: Float) {
        // While the bubble changes its size, a picture that is a little too large does as well.
        val fits = radius <= this.radius && radius > this.radius * SMALLEST
        if (!fits) this.radius = radius
        val isNew = look.follow(hat) || !fits
        if (isNew) frame.surround(hat, glass)
        if (grey != this.grey) {
            this.grey = grey
            shade.recolor(if (grey > 0f) greyed(grey, share = 1f, lift = 0f) else null)
            cover.recolor(if (grey > 0f) greyed(grey, GREY_SHARE, GREY_LIFT) else null)
        }
        shade.draw(pen, hat, this.radius, isNew)
        cover.draw(pen, hat, this.radius, isNew)
    }
}

/** A picture of a hat or its shadow, in less [detail] than the screen has if nobody sees it. */
private class HatPicture(
    studio: Studio,
    private val program: Program,
    private val frame: HatFrame,
    private val detail: Float,
    blend: Blend
) {
    private val picture = studio.picture(program, blend)

    fun recolor(matrix: FloatArray?) = picture.recolor(matrix)

    fun draw(pen: Pen, hat: HatMotion, radius: Float, isNew: Boolean) {
        val scale = radius * detail
        val middleX = ceil(-frame.left * scale) + EDGE
        val middleY = ceil(frame.high * scale) + EDGE
        if (isNew || picture.isLost) {
            val width = middleX + ceil(frame.right * scale) + EDGE
            val height = middleY + ceil(-frame.low * scale) + EDGE
            program.set(HatUniform.MIDDLE, middleX, middleY)
            program.set(HatUniform.RADIUS, scale)
            program.follow(hat)
            pen.redraw(picture, width.toInt(), height.toInt())
        }
        pen.saved {
            scale(1 / scale, 1 / scale)
            translate(-middleX, -middleY)
            picture(picture)
        }
    }

    private fun Program.follow(hat: HatMotion) {
        set(HatUniform.HAT_TURN, hat.turn.columns)
        set(HatUniform.HAT_LOW, hat.shape.low)
        set(HatUniform.HAT_HIGH, hat.shape.high)
        set(HatUniform.SWAY, hat.sway.x, hat.sway.y, hat.sway.z)
        set(HatUniform.SPIN, hat.spin)
        set(HatUniform.LIFT, hat.pose.x, hat.pose.y, hat.pose.z)
        set(HatUniform.GROWN, hat.pose.size)
        set(HatUniform.STRETCH, hat.pose.wide, hat.pose.tall)
        set(HatUniform.PIVOT, hat.pose.pivot)
        set(HatUniform.JOINTS, hat.shape.knots)
        set(HatUniform.WAYS, hat.shape.ways)
        set(HatUniform.HALVES, hat.shape.halves)
    }
}

/** What Pip's shader does to him while he is on hold. */
private fun greyed(grey: Float, share: Float, lift: Float): FloatArray {
    val matrix = FloatArray(ROWS * ROW)
    for (row in 0 until COLORS) {
        for (column in 0 until COLORS) {
            val own = if (row == column) 1 - grey else 0f
            matrix[row * ROW + column] = own + grey * share * GREY[column]
        }
        matrix[row * ROW + ROW - 1] = grey * lift * OPAQUE
    }
    matrix[COLORS * ROW + COLORS] = 1f
    return matrix
}

/** The name of its shaders, up to what they draw. */
private val PipHat.program get() = "hat_${name.lowercase()}"

/** The shadow is soft, so nobody sees it in less detail. */
private const val SHADE_DETAIL = 0.5f
private const val SMALLEST = 0.75f

/** Keeps the smoothed edge of a picture inside. */
private const val EDGE = 1f
private const val COLORS = 3
private const val ROWS = 4
private const val ROW = 5
private val GREY = floatArrayOf(0.25f, 0.65f, 0.1f)
private const val GREY_SHARE = 0.72f
private const val GREY_LIFT = 0.1f
private const val OPAQUE = 255
