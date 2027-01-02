package io.jeph.apollo.drawing

import android.graphics.Bitmap
import android.graphics.BlendMode
import android.graphics.Canvas
import android.graphics.ColorMatrixColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RenderNode
import android.graphics.RuntimeShader
import android.graphics.Shader
import androidx.core.graphics.applyCanvas
import androidx.core.graphics.createBitmap

/** Draws each step at once on the canvas that it is [on]. */
internal class CanvasPen(private val place: CanvasPlace = CanvasPlace()) :
    Pen,
    Place by place {
    private val canvas get() = place.canvas
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val shape = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeJoin = Paint.Join.ROUND }

    fun on(canvas: Canvas) = apply { place.canvas = canvas }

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
        canvas.drawPath(path.real, shape.spread(spread).with(color))

    override fun shape(path: Path, gradient: Gradient, spread: Float) =
        canvas.drawPath(path.real, shape.spread(spread).with(gradient))

    override fun icon(icon: Icon, side: Int, color: Int) =
        (icon as CanvasIcon).draw(canvas, side, color)

    override fun shade(program: Program, left: Float, top: Float, right: Float, bottom: Float) =
        canvas.drawRect(left, top, right, bottom, (program as CanvasProgram).paint)

    override fun redraw(picture: Picture, width: Int, height: Int) =
        (picture as CanvasPicture).redraw(width, height)

    override fun picture(picture: Picture) = canvas.drawRenderNode((picture as CanvasPicture).node)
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

/** Gets the source of a shader by its name from [source]. */
internal class CanvasStudio(private val source: (name: String) -> String) : Studio {
    override fun program(name: String): Program = CanvasProgram(RuntimeShader(source(name)))

    override fun picture(program: Program, blend: Blend): Picture =
        CanvasPicture((program as CanvasProgram).paint, blend)

    override fun path(build: PathBuilder.() -> Unit): Path = CanvasPath().apply(build)

    override fun forget(path: Path) = Unit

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
    private val line = linePaint().apply { strokeWidth = lineWidth }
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

private class CanvasProgram(private val shader: RuntimeShader) : Program {
    val paint = Paint().also { it.shader = shader }

    override fun set(uniform: Uniform, value: Float) = shader.setFloatUniform(uniform.key, value)

    override fun set(uniform: Uniform, x: Float, y: Float) =
        shader.setFloatUniform(uniform.key, x, y)

    override fun set(uniform: Uniform, x: Float, y: Float, z: Float) =
        shader.setFloatUniform(uniform.key, x, y, z)

    override fun set(uniform: Uniform, values: FloatArray) =
        shader.setFloatUniform(uniform.key, values)
}

/** A texture that Android keeps on the graphics chip for as long as it is on the screen. */
private class CanvasPicture(private val drawing: Paint, blend: Blend) : Picture {
    val node = RenderNode("picture")
    private val showing = Paint().apply {
        blendMode = when (blend) {
            Blend.OVER -> BlendMode.SRC_OVER
            Blend.MULTIPLIED -> BlendMode.MODULATE
        }
    }

    init {
        node.setUseCompositingLayer(true, showing)
    }

    /** Android drops it with the window that it was in. */
    override val isLost get() = !node.hasDisplayList()

    override fun recolor(matrix: FloatArray?) {
        showing.colorFilter = matrix?.let(::ColorMatrixColorFilter)
        node.setUseCompositingLayer(true, showing)
    }

    fun redraw(width: Int, height: Int) {
        node.setPosition(0, 0, width, height)
        node.beginRecording().drawRect(0f, 0f, width.toFloat(), height.toFloat(), drawing)
        node.endRecording()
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

internal fun linePaint() = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    style = Paint.Style.STROKE
    strokeCap = Paint.Cap.ROUND
    strokeJoin = Paint.Join.ROUND
}

private fun Paint.spread(by: Float) = apply {
    style = if (by == 0f) Paint.Style.FILL else Paint.Style.FILL_AND_STROKE
    strokeWidth = by
}

private fun Paint.with(color: Int) = apply {
    shader = null
    this.color = color
}

private fun Paint.with(gradient: Gradient) = apply {
    shader = (gradient as CanvasGradient).shader
    color = OPAQUE
}

internal val Path.real get() = (this as CanvasPath).real

private const val OPAQUE = 0xFF000000.toInt()
