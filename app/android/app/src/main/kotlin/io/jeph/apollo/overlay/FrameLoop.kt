package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.view.View
import android.view.animation.AnimationUtils
import androidx.core.content.ContextCompat

internal const val FRAME_RATE = 30
private const val MILLIS_PER_SECOND = 1_000L
private const val VSYNC_LEAD_MS = 4L

/** Calls [draw] for every frame, for as long as the [view] is on a screen that is on. */
internal class FrameLoop(private val view: View, private val draw: () -> Unit = view::invalidate) :
    Runnable,
    View.OnAttachStateChangeListener {
    private val power = requireNotNull(view.context.getSystemService(PowerManager::class.java))
    private var scheduled = false
    private var due = 0L
    val enabled get() = power.isInteractive && ValueAnimator.areAnimatorsEnabled()
    val saving get() = power.isPowerSaveMode

    // A dimmed always-on display still counts as on for View.onScreenStateChanged.
    private val onPhoneChange = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (power.isInteractive) draw() else stop()
        }
    }

    // Android keeps only a weak reference and calls this from a binder thread.
    private val onScaleChange = ValueAnimator.DurationScaleChangeListener { view.post(draw) }

    init {
        view.addOnAttachStateChangeListener(this)
    }

    override fun onViewAttachedToWindow(view: View) {
        // SystemUI sends ACTION_USER_PRESENT, so it only reaches an exported receiver.
        val changes = IntentFilter(Intent.ACTION_SCREEN_ON).apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        }
        ContextCompat.registerReceiver(
            view.context,
            onPhoneChange,
            changes,
            ContextCompat.RECEIVER_EXPORTED
        )
        ValueAnimator.registerDurationScaleChangeListener(onScaleChange)
    }

    override fun onViewDetachedFromWindow(view: View) {
        stop()
        view.context.unregisterReceiver(onPhoneChange)
        ValueAnimator.unregisterDurationScaleChangeListener(onScaleChange)
    }

    /** Also lets the display slow down to [rate], so nothing else in the [view] may move faster. */
    fun pace(rate: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            view.requestedFrameRate = rate.toFloat()
        }
        next(rate)
    }

    fun next(rate: Int = FRAME_RATE) {
        // Android 17 can hold View.drawingTime a frame back, which would double the frame rate.
        val next = AnimationUtils.currentAnimationTimeMillis() + MILLIS_PER_SECOND / rate
        if (!view.isShown || (scheduled && due <= next)) return
        stop()
        due = next
        val delay = next - VSYNC_LEAD_MS - SystemClock.uptimeMillis()
        view.postOnAnimationDelayed(this, delay.coerceAtLeast(0L))
        scheduled = true
    }

    override fun run() {
        scheduled = false
        draw()
    }

    fun stop() {
        if (!scheduled) return
        view.removeCallbacks(this)
        scheduled = false
    }
}
