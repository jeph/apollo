package io.jeph.apollo.overlay

import android.graphics.Canvas
import android.graphics.Paint
import android.view.View

private const val PERIOD_MS = 1_600L
private const val DEGREES_PER_MS = 360f / PERIOD_MS
private const val SWEEP = 110f
private const val STROKE_DP = 3f

internal class BubbleSpinner(private val view: View, scale: Float) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = badgeFill(false)
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeWidth = STROKE_DP * scale
    }
    private val frames = FrameLoop(view)

    fun draw(canvas: Canvas, x: Float, y: Float, radius: Float) {
        val animate = frames.enabled
        val angle = if (animate) (view.drawingTime % PERIOD_MS) * DEGREES_PER_MS else 0f
        val r = radius - paint.strokeWidth
        canvas.drawArc(x - r, y - r, x + r, y + r, angle, SWEEP, false, paint)
        if (animate) frames.next()
    }

    fun stop() = frames.stop()

    fun detached() = frames.detached()

    fun screenChanged(state: Int) = frames.screenChanged(state)
}
