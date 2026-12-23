package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.view.View

private const val FRAME_MS = 1_000L / 30
private const val VSYNC_LEAD_MS = 4L

internal class FrameLoop(private val view: View) : Runnable {
    private var screenOn = true
    private var scheduled = false
    val enabled get() = screenOn && animationsEnabled()

    fun next() {
        if (scheduled || !view.isShown) return
        val delay = view.drawingTime + FRAME_MS - VSYNC_LEAD_MS - SystemClock.uptimeMillis()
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

    fun detached() {
        stop()
        screenOn = true
    }

    fun screenChanged(state: Int) {
        screenOn = state == View.SCREEN_STATE_ON
        if (screenOn) view.invalidate() else stop()
    }
}
