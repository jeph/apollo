package io.jeph.apollo.assistant.orb

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import androidx.core.graphics.withTranslation
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

private const val BLUE = 0xff5485fa.toInt()
private const val VIOLET = 0xffa27bf6.toInt()
private const val PINK = 0xfffcb5e0.toInt()
private const val LAVENDER = 0xffc9b5ff.toInt()
private const val CLEAR_LAVENDER = 0x00c9b5ff
private const val CLEAR_WHITE = 0x00ffffff
private const val PEARL = 0xffffe6f7.toInt()
private const val DROPLET = 0xfff799d6.toInt()
private const val GRADIENT_REACH = 0.42f
private const val SHINE_X = -0.22f
private const val SHINE_Y = -0.29f
private const val SHINE_RADIUS = 0.24f
private const val RIM_START = 0.7f
private const val STROKE = 0.05f
private const val INNER_RING = 0.7f
private const val OUTER_RING = 0.84f
private const val RING_ALPHA = 255
private const val OUTER_RING_ALPHA = 110
private const val ARC_START = -60f
private const val ARC_SWEEP = 110f
private const val DROPLET_X = 0.5f
private const val DROPLET_Y = -0.47f
private const val DROPLET_RADIUS = 0.15f
private const val GLINT_OFFSET = 0.05f
private const val GREY_SATURATION = 0.15f
private const val GREY_BRIGHTNESS = 0.82f
private const val OUTLINE_POINTS = 90
private const val OUTLINE_SIZE = 0.96f * ORB_BODY_RATIO
private const val WIDE_LUMPS = 0.075f
private const val SMALL_LUMPS = 0.055f

internal class GradientOrbPainter : OrbPainter {
    override val animated = false

    private val outline = Path().apply {
        repeat(OUTLINE_POINTS) {
            val angle = 2 * PI.toFloat() * it / OUTLINE_POINTS
            val lumps = WIDE_LUMPS * sin(2 * angle + 1) + SMALL_LUMPS * sin(3 * angle)
            val radius = OUTLINE_SIZE * sqrt(1 + lumps)
            val x = radius * cos(angle)
            val y = radius * sin(angle)
            if (it == 0) moveTo(x, y) else lineTo(x, y)
        }
        close()
    }
    private val body = fill(
        LinearGradient(
            GRADIENT_REACH,
            -GRADIENT_REACH,
            -GRADIENT_REACH,
            GRADIENT_REACH,
            intArrayOf(BLUE, BLUE, VIOLET, PINK),
            null,
            Shader.TileMode.CLAMP
        )
    )
    private val rim = fill(
        RadialGradient(
            0f,
            0f,
            ORB_BODY_RATIO,
            intArrayOf(CLEAR_LAVENDER, CLEAR_LAVENDER, LAVENDER),
            floatArrayOf(0f, RIM_START, 1f),
            Shader.TileMode.CLAMP
        )
    )
    private val shine = fill(
        RadialGradient(
            SHINE_X,
            SHINE_Y,
            SHINE_RADIUS,
            Color.WHITE,
            CLEAR_WHITE,
            Shader.TileMode.CLAMP
        )
    )
    private val droplet = fill(
        RadialGradient(
            -GLINT_OFFSET,
            -GLINT_OFFSET,
            DROPLET_RADIUS,
            PEARL,
            DROPLET,
            Shader.TileMode.CLAMP
        )
    )
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = VIOLET
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeWidth = STROKE
    }

    private val greying = Paint().apply {
        val color = ColorMatrix().apply {
            setSaturation(GREY_SATURATION)
            postConcat(
                ColorMatrix().apply {
                    setScale(GREY_BRIGHTNESS, GREY_BRIGHTNESS, GREY_BRIGHTNESS, 1f)
                }
            )
        }
        colorFilter = ColorMatrixColorFilter(color)
    }

    override fun draw(canvas: Canvas, side: Float, motion: OrbMotion) {
        canvas.scale(side / 2, side / 2)
        canvas.translate(1f, 1f)
        if (motion.muted) {
            val layer = canvas.saveLayer(-1f, -1f, 1f, 1f, greying)
            drawBody(canvas, motion)
            canvas.restoreToCount(layer)
        } else {
            drawBody(canvas, motion)
        }
        val droplet = motion.droplet
        if (droplet.presence > 0f) {
            drawDroplet(
                canvas,
                droplet.x * motion.facing * BODY_REACH,
                -droplet.y * BODY_REACH,
                droplet.radius * BODY_REACH
            )
        }
    }

    private fun drawBody(canvas: Canvas, motion: OrbMotion) {
        canvas.drawPath(outline, body)
        canvas.drawPath(outline, rim)
        canvas.drawCircle(SHINE_X, SHINE_Y, SHINE_RADIUS, shine)
        when (motion.mood) {
            OrbMood.RESTING -> Unit

            OrbMood.LISTENING -> drawRing(canvas, INNER_RING, RING_ALPHA)

            OrbMood.WORKING -> drawArc(canvas)

            OrbMood.SPEAKING -> {
                drawRing(canvas, INNER_RING, RING_ALPHA)
                drawRing(canvas, OUTER_RING, OUTER_RING_ALPHA)
            }

            OrbMood.UNREAD ->
                drawDroplet(canvas, DROPLET_X * motion.facing, DROPLET_Y, DROPLET_RADIUS)
        }
    }

    private fun drawDroplet(canvas: Canvas, x: Float, y: Float, radius: Float) =
        canvas.withTranslation(x, y) {
            val scale = radius / DROPLET_RADIUS
            scale(scale, scale)
            drawCircle(0f, 0f, DROPLET_RADIUS, droplet)
        }

    private fun drawRing(canvas: Canvas, radius: Float, alpha: Int) {
        line.alpha = alpha
        canvas.drawCircle(0f, 0f, radius, line)
    }

    private fun drawArc(canvas: Canvas) {
        line.alpha = RING_ALPHA
        canvas.drawArc(
            -INNER_RING,
            -INNER_RING,
            INNER_RING,
            INNER_RING,
            ARC_START,
            ARC_SWEEP,
            false,
            line
        )
    }

    private fun fill(gradient: Shader) = Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = gradient }
}
