package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import android.graphics.BlendMode
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.graphics.RenderNode
import android.graphics.RuntimeShader
import androidx.core.graphics.withSave
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.pip.hat.HatFrame
import io.jeph.apollo.assistant.orb.pip.hat.HatLook
import io.jeph.apollo.assistant.orb.pip.hat.HatMotion
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.math.ceil

/**
 * Draws a hat and its shadow on Pip's skin. A hat takes much longer to draw than Pip, so this keeps
 * a picture of both and only draws them again once the hat looks different on the head.
 */
internal class HatPainter(resources: Resources, hat: PipHat) {
    private val glass = hat.fit.glass
    private val frame = HatFrame()
    private val shade = HatPicture(
        resources.hatShader(hat, R.raw.hat_shade),
        HatFrame(left = -1f, right = 1f, low = -1f, high = 1f),
        detail = SHADE_DETAIL,
        BlendMode.MODULATE
    )
    private val cover = HatPicture(
        resources.hatShader(hat, R.raw.hat_draw).apply {
            setFloatUniform("glass", glass)
            setFloatUniform("shine", if (hat.fit.shines) 1f else 0f)
        },
        frame,
        detail = 1f,
        BlendMode.SRC_OVER
    )
    private val look = HatLook()
    private var radius = 0f
    private var grey = 0f

    /** On a head of radius 1 around 0, which is [radius] pixels on the screen. */
    fun draw(canvas: Canvas, hat: HatMotion, radius: Float, grey: Float) {
        // While the bubble changes its size, a picture that is a little too large does as well.
        val fits = radius <= this.radius && radius > this.radius * SMALLEST
        if (!fits) this.radius = radius
        val isNew = look.follow(hat) || !fits
        if (isNew) frame.surround(hat, glass)
        if (grey != this.grey) {
            this.grey = grey
            shade.filter(if (grey > 0f) greyFilter(grey, share = 1f, lift = 0f) else null)
            cover.filter(if (grey > 0f) greyFilter(grey, GREY_SHARE, GREY_LIFT) else null)
        }
        shade.draw(canvas, hat, this.radius, isNew)
        cover.draw(canvas, hat, this.radius, isNew)
    }
}

/** A texture that Android keeps on the graphics chip for as long as it is on the screen. */
private class HatPicture(
    private val shader: RuntimeShader,
    private val frame: HatFrame,
    private val detail: Float,
    blendMode: BlendMode
) {
    private val node = RenderNode("hat")
    private val drawing = Paint().also { it.shader = shader }
    private val showing = Paint().also { it.blendMode = blendMode }

    init {
        node.setUseCompositingLayer(true, showing)
    }

    fun filter(filter: ColorFilter?) {
        showing.colorFilter = filter
        node.setUseCompositingLayer(true, showing)
    }

    fun draw(canvas: Canvas, hat: HatMotion, radius: Float, isNew: Boolean) {
        val scale = radius * detail
        val middleX = ceil(-frame.left * scale) + EDGE
        val middleY = ceil(frame.high * scale) + EDGE
        // Android drops the picture with the window that it was in.
        if (isNew || !node.hasDisplayList()) {
            val width = middleX + ceil(frame.right * scale) + EDGE
            val height = middleY + ceil(-frame.low * scale) + EDGE
            shader.setFloatUniform("middle", middleX, middleY)
            shader.setFloatUniform("radius", scale)
            shader.follow(hat)
            node.setPosition(0, 0, width.toInt(), height.toInt())
            node.beginRecording().drawRect(0f, 0f, width, height, drawing)
            node.endRecording()
        }
        canvas.withSave {
            scale(1 / scale, 1 / scale)
            translate(-middleX, -middleY)
            drawRenderNode(node)
        }
    }

    private fun RuntimeShader.follow(hat: HatMotion) {
        setFloatUniform("hatTurn", hat.turn.columns)
        setFloatUniform("hatLow", hat.shape.low)
        setFloatUniform("hatHigh", hat.shape.high)
        setFloatUniform("sway", hat.sway.x, hat.sway.y, hat.sway.z)
        setFloatUniform("spin", hat.spin)
        setFloatUniform("lift", hat.pose.x, hat.pose.y, hat.pose.z)
        setFloatUniform("grown", hat.pose.size)
        setFloatUniform("stretch", hat.pose.wide, hat.pose.tall)
        setFloatUniform("pivot", hat.pose.pivot)
        setFloatUniform("joints", hat.shape.knots)
        setFloatUniform("ways", hat.shape.ways)
        setFloatUniform("halves", hat.shape.halves)
    }
}

private fun Resources.hatShader(hat: PipHat, main: Int) =
    shader(R.raw.shader_tools, R.raw.hat_shapes, hat.shader, R.raw.hat_light, main)

/** What Pip's shader does to him while he is on hold. */
private fun greyFilter(grey: Float, share: Float, lift: Float): ColorFilter {
    val matrix = ColorMatrix()
    for (row in 0 until COLORS) {
        for (column in 0 until COLORS) {
            val own = if (row == column) 1 - grey else 0f
            matrix.array[row * MATRIX_ROW + column] = own + grey * share * GREY[column]
        }
        matrix.array[row * MATRIX_ROW + MATRIX_ROW - 1] = grey * lift * OPAQUE
    }
    return ColorMatrixColorFilter(matrix)
}

/** The shadow is soft, so nobody sees it in less detail. */
private const val SHADE_DETAIL = 0.5f
private const val SMALLEST = 0.75f

/** Keeps the smoothed edge of a picture inside. */
private const val EDGE = 1f
private const val COLORS = 3
private const val MATRIX_ROW = 5
private val GREY = floatArrayOf(0.25f, 0.65f, 0.1f)
private const val GREY_SHARE = 0.72f
private const val GREY_LIFT = 0.1f
private const val OPAQUE = 255
