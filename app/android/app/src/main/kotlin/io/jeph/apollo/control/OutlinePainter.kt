package io.jeph.apollo.control

import android.graphics.Canvas
import android.graphics.Path
import android.graphics.RectF

private const val LINE = 3.5f
private const val CORNER = 12f
private const val GAP = 4f
private const val GAP_AT_FIRST = 18f
private const val SMALLEST = 20f
private const val FLASH = 0.22f
private const val SPREAD_LINE = 3f
private const val SPREAD_BY = 22f
private const val NAME_PADDING = 14f
private const val NAME_HEIGHT = 32f
private const val NAME_WIDTH = 240f
private const val NAME_FROM_CORNER = 12f

/** Draws a frame around elements. Sizes are in dp. */
internal class OutlinePainter(
    private val brush: MarkBrush,
    private val fingers: FingerPainter,
    private val display: () -> Box
) {
    private val path = Path()
    private val rect = RectF()

    fun draw(canvas: Canvas, live: LiveMark, mark: Mark.Outline, at: Moment) {
        val progress = live.progress
        val box = live.box(at.ms)?.atLeast(brush.dp(SMALLEST)) ?: return
        val alpha = progress.alpha(at)
        frame(box, mix(GAP_AT_FIRST, GAP, progress.come(at)))
        brush.line(alpha, LINE) { canvas.drawPath(path, it) }
        // A flash of most of the screen would be too much.
        if (progress.hasBegun(at.ms) && box.size * 2 < display().size) {
            brush.fill(FLASH * alpha) { canvas.drawPath(path, it) }
        }
        if (mark.touch == TouchManner.LONG_PRESS) {
            fingers.holdIn(canvas, box, progress, at)
        }
        mark.action?.let { name(canvas, box, it, alpha) }
        for (spread in progress.spreads(at, mark.touch)) {
            frame(box, GAP + SPREAD_BY * easeOut(spread))
            brush.line(1f - spread, SPREAD_LINE) { canvas.drawPath(path, it) }
        }
    }

    /** Leaves the frame [gap] outside of the box, but always on the screen. */
    private fun frame(box: Box, gap: Float) {
        val frame = box.grown(brush.dp(gap)).within(display().grown(-brush.dp(LINE)))
        val corner = minOf(brush.dp(CORNER + gap), frame.height / 2, frame.width / 2)
        path.rewind()
        rect.set(frame.left, frame.top, frame.right, frame.bottom)
        path.addRoundRect(rect, corner, corner, Path.Direction.CW)
    }

    private fun name(canvas: Canvas, box: Box, action: String, alpha: Float) {
        val display = display()
        val padding = brush.dp(NAME_PADDING)
        val margin = brush.dp(GAP)
        val most = minOf(brush.dp(NAME_WIDTH), display.width - 2 * (padding + margin))
        val words = brush.fitted(action, most)
        val text = brush.nameMetrics
        val halfWidth = brush.widthOf(words) / 2 + padding
        val halfHeight = maxOf(brush.dp(NAME_HEIGHT), text.descent - text.ascent + margin) / 2
        val x = (box.right - brush.dp(NAME_FROM_CORNER) - halfWidth)
            .coerceIn(margin + halfWidth, display.width - margin - halfWidth)
        val isRoomAbove = box.top - halfHeight > brush.dp(NAME_HEIGHT)
        val y = if (isRoomAbove) box.top - margin else box.bottom + margin
        rect.set(x - halfWidth, y - halfHeight, x + halfWidth, y + halfHeight)
        brush.line(alpha, 0f) { canvas.drawRoundRect(rect, halfHeight, halfHeight, it) }
        brush.fill(alpha) { canvas.drawRoundRect(rect, halfHeight, halfHeight, it) }
        brush.write(canvas, words, x, y - (text.ascent + text.descent) / 2, alpha)
    }
}

private fun Box.atLeast(size: Float): Box {
    val halfWidth = maxOf(width, size) / 2
    val halfHeight = maxOf(height, size) / 2
    return Box(middleX - halfWidth, middleY - halfHeight, middleX + halfWidth, middleY + halfHeight)
}
