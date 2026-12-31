package io.jeph.apollo.pilot

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.view.View
import androidx.core.graphics.toRect
import androidx.core.graphics.withTranslation
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.toScreenArea
import io.jeph.apollo.overlay.appFont
import kotlin.math.ceil

private const val SMALLEST_TEXT_DP = 12
private const val PADDING_DP = 8f
private const val CORNER_DP = 10f
private const val MARGIN_DP = 8f
private const val NARROWEST_SHARE = 0.5f
private const val POINTER_DP = 20f
private const val POINTER_EDGE_DP = 1.5f

// An arrow on a square whose edge is 1, with its tip in the corner.
private val ARROW =
    listOf(0f to 0f, 0f to 1f, .28f to .76f, .45f to 1.1f, .62f to 1f, .46f to .68f, .8f to .68f)

/** Draws what Skydive draws, where it draws it. Covers the whole display. */
internal class InkView(context: Context) : View(context) {
    lateinit var picture: PictureFrame
    var onTurned = {}
    private val density = resources.displayMetrics.density
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val words = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = context.appFont("SemiBold")
    }
    private val path = Path()
    private val display get() = ScreenArea(0, 0, width, height)
    var marks = emptyList<InkMark>()
        set(value) {
            field = value
            invalidate()
        }
    var pointer: PicturePoint? = null
        set(value) {
            field = value
            invalidate()
        }

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
    }

    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        super.onSizeChanged(width, height, oldWidth, oldHeight)
        if (oldWidth == 0) return
        pointer = null
        onTurned()
    }

    override fun onDraw(canvas: Canvas) {
        marks.filterIsInstance<InkMark.Stroke>().sortedByDescending { it.isMarker }
            .forEach { draw(canvas, it) }
        // No platter may cover the words of another text.
        val texts = marks.filterIsInstance<InkMark.Text>().map(::arrange)
        texts.forEach { it.drawPlatter(canvas) }
        texts.forEach { it.drawWords(canvas) }
        pointer?.let { point(canvas, it) }
    }

    fun areaOf(mark: InkMark) = when (mark) {
        is InkMark.Text -> arrange(mark).platter

        is InkMark.Stroke -> {
            val radius = mark.width / 2
            RectF(
                x(mark.points.minOf { it.x } - radius),
                y(mark.points.minOf { it.y } - radius),
                x(mark.points.maxOf { it.x } + radius),
                y(mark.points.maxOf { it.y } + radius)
            )
        }
    }.toRect().toScreenArea()

    private fun x(point: Double) = (point.toFloat() - picture.left(display)) / scale

    private fun y(point: Double) = (point.toFloat() - picture.top(display)) / scale

    private val scale get() = picture.scale(display)

    private fun draw(canvas: Canvas, mark: InkMark.Stroke) {
        stroke.color = if (mark.isMarker) {
            markerColor(mark.color)
        } else {
            inkColor(mark.color) ?: Color.RED
        }
        stroke.strokeWidth = mark.width.toFloat() / scale
        path.rewind()
        path.moveTo(x(mark.points.first().x), y(mark.points.first().y))
        // A lone point still leaves a dot.
        mark.points.drop(1).ifEmpty { mark.points }.forEach { path.lineTo(x(it.x), y(it.y)) }
        canvas.drawPath(path, stroke)
    }

    private fun arrange(mark: InkMark.Text): Written {
        val colors = textColors(mark.color, mark.ground)
        val words = TextPaint(words)
        words.color = colors.text
        words.textSize = (mark.size.toFloat() / scale).coerceAtLeast(SMALLEST_TEXT_DP * density)
        val padding = PADDING_DP * density
        val margin = MARGIN_DP * density
        val widest = width - 2 * (margin + padding)
        val room = (width - x(mark.at.x) - margin - padding)
            .coerceIn(widest * NARROWEST_SHARE, widest)
        val wanted = mark.text.lines().maxOf { ceil(words.measureText(it)) }
        val text = StaticLayout.Builder
            .obtain(mark.text, 0, mark.text.length, words, minOf(wanted, room).toInt())
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setIncludePad(false)
            .build()
        val left = x(mark.at.x).coerceAtMost(width - margin - padding - text.width)
            .coerceAtLeast(margin + padding)
        val top = y(mark.at.y).coerceAtMost(height - margin - padding - text.height)
            .coerceAtLeast(margin + padding)
        return Written(text, left, top, colors.ground)
    }

    private inner class Written(
        private val text: StaticLayout,
        private val left: Float,
        private val top: Float,
        private val ground: Int
    ) {
        val platter = RectF(left, top, left + text.width, top + text.height)
            .apply { inset(-PADDING_DP * density, -PADDING_DP * density) }

        fun drawPlatter(canvas: Canvas) {
            fill.color = ground
            canvas.drawRoundRect(platter, CORNER_DP * density, CORNER_DP * density, fill)
        }

        fun drawWords(canvas: Canvas) = canvas.withTranslation(left, top) { text.draw(this) }
    }

    private fun point(canvas: Canvas, at: PicturePoint) {
        val size = POINTER_DP * density
        val left = x(at.x.toDouble())
        val top = y(at.y.toDouble())
        path.rewind()
        ARROW.forEachIndexed { index, (x, y) ->
            if (index == 0) path.moveTo(left, top) else path.lineTo(left + x * size, top + y * size)
        }
        path.close()
        fill.color = Color.BLACK
        canvas.drawPath(path, fill)
        stroke.color = Color.WHITE
        stroke.strokeWidth = POINTER_EDGE_DP * density
        canvas.drawPath(path, stroke)
    }
}
