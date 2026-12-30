package io.jeph.apollo.control

import android.graphics.Canvas
import android.graphics.Path
import android.graphics.RectF
import android.view.ContextThemeWrapper
import android.view.View
import androidx.core.graphics.withTranslation
import io.jeph.apollo.R
import kotlin.math.PI
import kotlin.math.pow
import kotlin.math.sin

private const val SIGN_WIDTH = 28f
private const val SIGN_LENGTH = 35f
private const val CHEVRONS = 3
private const val CHEVRON = 12f
private const val CHEVRON_LINE = 4f
private const val CHEVRON_GAP = 13f
private const val CHEVRON_TURN_MS = 420f
private const val CHEVRON_DIM = 0.35f

private const val GLOW_RINGS = 12
private const val GLOW_WIDTH = 44f
private const val GLOW_RING_ALPHA = 0.07f
private const val GLOW_LINE = 5f
private const val GLOW_ATTACK = 0.6f

/** Draws at places of the display. Sizes are in dp. */
internal class MarkPainter(private val view: View) {
    private val brush = MarkBrush(ContextThemeWrapper(view.context, R.style.NormalTheme))
    private val fingers = FingerPainter(brush)
    private val outlines = OutlinePainter(brush, fingers) {
        Box(0f, 0f, view.width.toFloat(), view.height.toFloat())
    }
    private val path = Path()
    private val rect = RectF()

    fun draw(canvas: Canvas, drawing: Drawing, at: Moment) = when (drawing) {
        is Glow -> glow(canvas, drawing.share(at.ms), at.isMoving)
        is LiveMark -> draw(canvas, drawing, at)
    }

    private fun draw(canvas: Canvas, live: LiveMark, at: Moment) = when (val mark = live.mark) {
        is Mark.Outline -> outlines.draw(canvas, live, mark, at)
        is Mark.Spot -> fingers.spot(canvas, live.progress, mark, at)
        is Mark.Way -> fingers.way(canvas, live, mark, at)
        is Mark.Sign -> sign(canvas, live, mark.direction, at)
    }

    private fun sign(canvas: Canvas, live: LiveMark, direction: ScrollDirection, at: Moment) {
        val place = live.signAt ?: return
        val alpha = live.progress.alpha(at)
        val since = live.progress.sinceBegun(at.ms) ?: 0
        val width = brush.dp(SIGN_WIDTH)
        val length = brush.dp(SIGN_LENGTH)
        canvas.withTranslation(place.x.toFloat(), place.y.toFloat()) {
            rotate(direction.turn)
            rect.set(-width, -length, width, length)
            brush.panel(alpha) { drawRoundRect(rect, width, width, it) }
            repeat(CHEVRONS) { index ->
                val turn = sin((since / CHEVRON_TURN_MS - index / (CHEVRONS + 1f)) * PI.toFloat())
                val lit = if (at.isMoving) mix(CHEVRON_DIM, 1f, maxOf(0f, turn)) else 1f
                path.chevron(
                    half = brush.dp(CHEVRON),
                    tipY = brush.dp((index - 1) * CHEVRON_GAP + CHEVRON / 2)
                )
                brush.glow(alpha * lit, CHEVRON_LINE) { drawPath(path, it) }
            }
        }
    }

    private fun glow(canvas: Canvas, share: Float, isMoving: Boolean) {
        val strength = if (isMoving) sin(PI.toFloat() * share.pow(GLOW_ATTACK)) else 1f
        path.rewind()
        rect.set(0f, 0f, view.width.toFloat(), view.height.toFloat())
        path.addRoundRect(rect, view.rootWindowInsets.cornerRadii(), Path.Direction.CW)
        repeat(GLOW_RINGS) { ring ->
            val width = GLOW_WIDTH * (ring + 1) / GLOW_RINGS
            brush.glow(GLOW_RING_ALPHA * strength, width) { canvas.drawPath(path, it) }
        }
        brush.glow(strength, GLOW_LINE) { canvas.drawPath(path, it) }
    }
}

/** Points down. */
internal fun Path.chevron(half: Float, tipY: Float) {
    rewind()
    moveTo(-half, tipY - half)
    lineTo(0f, tipY)
    lineTo(half, tipY - half)
}

private val ScrollDirection.turn
    get() = when (this) {
        ScrollDirection.DOWN -> 0f
        ScrollDirection.LEFT -> 90f
        ScrollDirection.UP -> 180f
        ScrollDirection.RIGHT -> 270f
    }
