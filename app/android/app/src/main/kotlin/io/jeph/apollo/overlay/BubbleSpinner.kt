package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.graphics.Canvas
import android.graphics.Paint
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.view.View

private const val PERIOD_MS = 1_600L
private const val DEGREES_PER_MS = 360f / PERIOD_MS
private const val SWEEP = 110f
private const val STROKE_DP = 3f
private const val FRAME_MS = 1_000L / 30
private const val VSYNC_LEAD_MS = 4L

internal class BubbleSpinner(private val view: View, scale: Float) : Runnable {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = badgeFill(false)
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeWidth = STROKE_DP * scale
    }
    private var screenOn = true
    private var scheduled = false

    fun draw(canvas: Canvas, x: Float, y: Float, radius: Float) {
        val time = view.drawingTime
        val animate = screenOn && animationsEnabled()
        val angle = if (animate) (time % PERIOD_MS) * DEGREES_PER_MS else 0f
        val r = radius - paint.strokeWidth
        canvas.drawArc(x - r, y - r, x + r, y + r, angle, SWEEP, false, paint)
        if (!animate || scheduled || !view.isShown) return
        val delay = time + FRAME_MS - VSYNC_LEAD_MS - SystemClock.uptimeMillis()
        view.postOnAnimationDelayed(this, delay.coerceAtLeast(0L))
        scheduled = true
    }

    private fun animationsEnabled() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        ValueAnimator.areAnimatorsEnabled()
    } else {
        Settings.Global.getFloat(
            view.context.contentResolver,
            Settings.Global.ANIMATOR_DURATION_SCALE,
            1f
        ) != 0f
    }

    override fun run() {
        scheduled = false
        view.invalidate()
    }

    fun stop() {
        if (!scheduled) return
        view.removeCallbacks(this)
        scheduled = false
    }

    fun screenChanged(state: Int) {
        screenOn = state == View.SCREEN_STATE_ON
        if (screenOn) view.invalidate() else stop()
    }
}
