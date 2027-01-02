package io.jeph.apollo.drawing

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import androidx.core.graphics.applyCanvas
import androidx.core.graphics.createBitmap

/** Draws each step at once on its canvas, which has to be set before the first one. */
internal class CanvasPen(private val place: CanvasPlace = CanvasPlace()) :
    Pen,
    Place by place {
    var canvas by place::canvas
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val spreading = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL_AND_STROKE
        strokeJoin = Paint.Join.ROUND
    }

    override fun rectangle(left: Float, top: Float, right: Float, bottom: Float, color: Int) =
        canvas.drawRect(left, top, right, bottom, fill.with(color))

    override fun rectangle(
        left: Float,
        top: Float,
        right: Float,
        bottom: Float,
        gradient: Gradient
    ) = canvas.drawRect(left, top, right, bottom, fill.with(gradient))

    override fun circle(radius: Float, color: Int) =
        canvas.drawCircle(0f, 0f, radius, fill.with(color))

    override fun circle(radius: Float, gradient: Gradient) =
        canvas.drawCircle(0f, 0f, radius, fill.with(gradient))

    override fun shape(path: Path, color: Int, spread: Float) =
        canvas.drawPath(path.real, paint(spread).with(color))

    override fun shape(path: Path, gradient: Gradient, spread: Float) =
        canvas.drawPath(path.real, paint(spread).with(gradient))

    override fun icon(icon: Icon, side: Int, color: Int) =
        (icon as CanvasIcon).draw(canvas, side, color)

    private fun paint(spread: Float) =
        if (spread == 0f) fill else spreading.apply { strokeWidth = spread }
}

internal class CanvasPlace : Place {
    lateinit var canvas: Canvas

    override fun save() {
        val _ = canvas.save()
    }

    override fun restore() = canvas.restore()

    override fun translate(x: Float, y: Float) = canvas.translate(x, y)

    override fun scale(x: Float, y: Float) = canvas.scale(x, y)

    override fun rotate(degrees: Float) = canvas.rotate(degrees)
}

internal object CanvasStudio : Studio {
    override fun path(build: PathBuilder.() -> Unit): Path = CanvasPath().apply(build)

    override fun icon(side: Float, lineWidth: Float, build: PathBuilder.() -> Unit): Icon =
        CanvasIcon(side, lineWidth, CanvasPath().apply(build).real)

    override fun linear(
        fromX: Float,
        fromY: Float,
        toX: Float,
        toY: Float,
        from: Int,
        to: Int
    ): Gradient =
        CanvasGradient(LinearGradient(fromX, fromY, toX, toY, from, to, Shader.TileMode.CLAMP))

    override fun radial(radius: Float, from: Int, to: Int): Gradient =
        CanvasGradient(RadialGradient(0f, 0f, radius, from, to, Shader.TileMode.CLAMP))
}

/** The graphics chip draws such thin lines with jagged edges, so this keeps a picture of them. */
private class CanvasIcon(
    private val side: Float,
    lineWidth: Float,
    private val path: android.graphics.Path
) : Icon {
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        strokeWidth = lineWidth
    }
    private val showing = Paint(Paint.FILTER_BITMAP_FLAG)
    private var picture: Bitmap? = null

    fun draw(canvas: Canvas, side: Int, color: Int) {
        if (side <= 0) return
        val picture = picture?.takeIf { it.width == side } ?: picture(side).also { picture = it }
        showing.color = color
        canvas.drawBitmap(picture, -side / 2f, -side / 2f, showing)
    }

    private fun picture(side: Int) = createBitmap(side, side, Bitmap.Config.ALPHA_8).applyCanvas {
        scale(side / this@CanvasIcon.side, side / this@CanvasIcon.side)
        drawPath(path, line)
    }
}

private class CanvasGradient(val shader: Shader) : Gradient

private class CanvasPath :
    Path,
    PathBuilder {
    val real = android.graphics.Path()

    override fun moveTo(x: Float, y: Float) = real.moveTo(x, y)

    override fun lineTo(x: Float, y: Float) = real.lineTo(x, y)

    override fun quadTo(x1: Float, y1: Float, x: Float, y: Float) = real.quadTo(x1, y1, x, y)

    override fun conicTo(x1: Float, y1: Float, x: Float, y: Float, weight: Float) =
        real.conicTo(x1, y1, x, y, weight)

    override fun close() = real.close()
}

private fun Paint.with(color: Int) = apply {
    shader = null
    this.color = color
}

private fun Paint.with(gradient: Gradient) = apply {
    shader = (gradient as CanvasGradient).shader
    color = OPAQUE
}

private val Path.real get() = (this as CanvasPath).real

private const val OPAQUE = 0xFF000000.toInt()
