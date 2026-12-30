package io.jeph.apollo.control

import android.graphics.Canvas
import android.graphics.Path
import android.graphics.RectF
import androidx.core.graphics.withSave

private const val FINGER = 17f
private const val FINGER_ALPHA = 0.6f
private const val AIM = 24f
private const val AIM_AT_FIRST = 46f
private const val AIM_LINE = 3.5f
private const val RIPPLE = 52f
private const val RIPPLE_LINE = 3f
private const val HOLD = 30f
private const val SMALLEST_HOLD = 8f
private const val HOLD_LINE = 4f
private const val FULL_CIRCLE = 360f
private const val TOP = -90f
private const val TRAIL = 9f
private const val TRAIL_ALPHA = 0.55f
private const val HEAD = 10f

/** Draws where fingers touch the screen. Sizes are in dp. */
internal class FingerPainter(private val brush: MarkBrush) {
    private val path = Path()
    private val rect = RectF()

    fun spot(canvas: Canvas, progress: MarkProgress, mark: Mark.Spot, at: Moment) {
        val x = mark.at.x.toFloat()
        val y = mark.at.y.toFloat()
        aim(canvas, x, y, progress, at)
        if (mark.touch == TouchManner.LONG_PRESS) hold(canvas, x, y, progress, at, HOLD)
        ripples(canvas, x, y, progress.spreads(at, mark.touch))
        finger(canvas, x, y, progress, at)
    }

    fun way(canvas: Canvas, live: LiveMark, mark: Mark.Way, at: Moment) {
        val progress = live.progress
        val since = progress.sinceBegun(at.ms)?.takeIf { at.isMoving } ?: 0
        val gone = share(since, if (mark.isHeld) holdMs else 0, mark.moveMs)
        val alpha = progress.alpha(at)
        for (track in live.tracks) {
            if (gone < 1f) ahead(canvas, track, gone, alpha)
            if (gone > 0f) {
                track.part(0f, gone, path)
                brush.line(TRAIL_ALPHA * alpha, TRAIL) { canvas.drawPath(path, it) }
            }
            track.at(0f) { x, y -> aim(canvas, x, y, progress, at) }
            track.at(1f) { x, y -> ripples(canvas, x, y, progress.spreads(at, touch = null)) }
            track.at(gone) { x, y ->
                if (mark.isHeld) hold(canvas, x, y, progress, at, HOLD)
                finger(canvas, x, y, progress, at)
            }
        }
    }

    private fun ahead(canvas: Canvas, track: Track, gone: Float, alpha: Float) {
        track.part(gone, 1f, path)
        brush.line(alpha, AIM_LINE, isDotted = true) { canvas.drawPath(path, it) }
        path.chevron(brush.dp(HEAD), tipY = 0f)
        canvas.withSave {
            track.at(1f, ::translate)
            rotate(track.headingAtEnd() + TOP)
            brush.line(alpha, AIM_LINE) { drawPath(path, it) }
        }
    }

    /** Closes in on the place, and is gone once the finger is there. */
    private fun aim(canvas: Canvas, x: Float, y: Float, progress: MarkProgress, at: Moment) {
        if (progress.hasBegun(at.ms)) return
        val radius = brush.dp(mix(AIM_AT_FIRST, AIM, progress.come(at)))
        brush.line(progress.alpha(at), AIM_LINE) { canvas.drawCircle(x, y, radius, it) }
    }

    private fun finger(canvas: Canvas, x: Float, y: Float, progress: MarkProgress, at: Moment) {
        val radius = brush.dp(FINGER * progress.come(at))
        brush.fill(FINGER_ALPHA * progress.alpha(at)) { canvas.drawCircle(x, y, radius, it) }
    }

    /** Fills a ring in [box] for as long as the finger has to stay. */
    fun holdIn(canvas: Canvas, box: Box, progress: MarkProgress, at: Moment) {
        val room = minOf(box.width, box.height) / 2 / brush.dp(1f) - HOLD_LINE
        hold(canvas, box.middleX, box.middleY, progress, at, room.coerceIn(SMALLEST_HOLD, HOLD))
    }

    private fun hold(
        canvas: Canvas,
        x: Float,
        y: Float,
        progress: MarkProgress,
        at: Moment,
        size: Float
    ) {
        val since = progress.sinceBegun(at.ms) ?: return
        val held = if (at.isMoving) share(since, 0, holdMs) else 1f
        val radius = brush.dp(size)
        rect.set(x - radius, y - radius, x + radius, y + radius)
        brush.line(progress.left(at.ms), HOLD_LINE) {
            canvas.drawArc(rect, TOP, FULL_CIRCLE * held, false, it)
        }
    }

    private fun ripples(canvas: Canvas, x: Float, y: Float, spreads: List<Float>) {
        for (spread in spreads) {
            val radius = brush.dp(mix(FINGER, RIPPLE, easeOut(spread)))
            brush.line(1f - spread, RIPPLE_LINE) { canvas.drawCircle(x, y, radius, it) }
        }
    }
}
