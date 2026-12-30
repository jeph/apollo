package io.jeph.apollo.control

import android.content.Context
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.util.TypedValue
import io.jeph.apollo.R
import io.jeph.apollo.overlay.appFont
import kotlin.math.roundToInt

private const val OPAQUE = 255
private const val EDGE_ALPHA = 0.8f
private const val EDGE = 1.5f
private const val DOTS = 11f
private const val NAME_SP = 14f

/** Draws in the accent colour with an edge that keeps it visible on an app of any colour. */
internal class MarkBrush(context: Context) {
    private val metrics = context.resources.displayMetrics
    private val accent = context.getColor(R.color.assistant_accent)
    private val contrast = context.getColor(R.color.assistant_accent_ink)
    private val panel = context.getColor(R.color.assistant_panel)
    private val dots = DashPathEffect(floatArrayOf(1f, dp(DOTS)), 0f)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val name = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = context.appFont("SemiBold")
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, NAME_SP, metrics)
        textAlign = Paint.Align.CENTER
    }
    val nameMetrics: Paint.FontMetrics = name.fontMetrics

    fun dp(value: Float) = value * metrics.density

    fun widthOf(words: String) = name.measureText(words)

    /** Returns [words], or as much of them as fits. */
    fun fitted(words: String, width: Float): String {
        if (widthOf(words) <= width) return words
        return words.take(name.breakText("$words…", true, width - widthOf("…"), null)) + "…"
    }

    fun write(canvas: Canvas, words: String, x: Float, y: Float, alpha: Float) {
        name.color = contrast
        name.alpha = alpha.toByteRange()
        canvas.drawText(words, x, y, name)
    }

    fun line(alpha: Float, width: Float, isDotted: Boolean = false, draw: (Paint) -> Unit) {
        paint.style = Paint.Style.STROKE
        paint.pathEffect = if (isDotted) dots else null
        paint.strokeWidth = dp(width + 2 * EDGE)
        draw(paint.colored(contrast, alpha * EDGE_ALPHA))
        paint.strokeWidth = dp(width)
        draw(paint.colored(accent, alpha))
        paint.pathEffect = null
    }

    fun fill(alpha: Float, draw: (Paint) -> Unit) = fill(accent, alpha, draw)

    fun panel(alpha: Float, draw: (Paint) -> Unit) = fill(panel, alpha, draw)

    fun glow(alpha: Float, width: Float, draw: (Paint) -> Unit) {
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = dp(width)
        draw(paint.colored(accent, alpha))
    }

    private fun fill(color: Int, alpha: Float, draw: (Paint) -> Unit) {
        paint.style = Paint.Style.FILL
        draw(paint.colored(color, alpha))
    }

    private fun Paint.colored(color: Int, alpha: Float) = apply {
        this.color = color
        this.alpha = alpha.toByteRange()
    }

    private fun Float.toByteRange() = (coerceIn(0f, 1f) * OPAQUE).roundToInt()
}
