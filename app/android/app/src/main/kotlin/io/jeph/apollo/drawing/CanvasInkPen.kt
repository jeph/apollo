package io.jeph.apollo.drawing

import android.graphics.Canvas
import android.graphics.Paint

internal class CanvasInkPen(private val pen: CanvasPen = CanvasPen()) :
    InkPen,
    Pen by pen {
    private lateinit var canvas: Canvas
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val line = linePaint()

    fun on(canvas: Canvas): InkPen {
        this.canvas = canvas
        pen.on(canvas)
        return this
    }

    override fun roundedRectangle(
        left: Float,
        top: Float,
        right: Float,
        bottom: Float,
        corner: Float,
        color: Int
    ) = canvas.drawRoundRect(
        left,
        top,
        right,
        bottom,
        corner,
        corner,
        fill.also { it.color = color }
    )

    override fun line(path: Path, width: Float, color: Int) {
        line.strokeWidth = width
        line.color = color
        canvas.drawPath(path.real, line)
    }

    override fun words(words: Words) = (words as CanvasWords).layout.draw(canvas)
}
