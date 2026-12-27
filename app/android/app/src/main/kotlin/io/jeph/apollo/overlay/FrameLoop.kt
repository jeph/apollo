package io.jeph.apollo.overlay

import android.animation.ValueAnimator
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.view.View
import android.view.animation.AnimationUtils
import kotlin.math.floor

internal const val FRAME_RATE = 30
private const val MILLIS_PER_SECOND = 1_000L
private const val VSYNC_LEAD_MS = 4L

/** A display that is said to refresh at 60 Hz can do so at 59.94 Hz. */
private const val REFRESH_TOLERANCE = 0.1f

/**
 * At least about [rate], but with the same number of refreshes of the display between any two
 * frames. Motion stutters if that number changes, as with 60 frames a second at 90 Hz.
 */
internal fun evenFrameRate(rate: Int, refreshRate: Float): Float {
    val refreshes = floor(refreshRate / rate + REFRESH_TOLERANCE)
    return if (refreshes < 1f) rate.toFloat() else refreshRate / refreshes
}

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
    private val phoneChanges = ActionReceiver(
        view.context,
        Intent.ACTION_SCREEN_ON,
        Intent.ACTION_SCREEN_OFF,
        Intent.ACTION_USER_PRESENT,
        PowerManager.ACTION_POWER_SAVE_MODE_CHANGED,
        // SystemUI sends ACTION_USER_PRESENT, so it only reaches an exported receiver.
        exported = true
    ) { if (power.isInteractive) draw() else stop() }

    // Android keeps only a weak reference and calls this from a binder thread.
    private val onScaleChange = ValueAnimator.DurationScaleChangeListener { view.post(draw) }

    init {
        view.addOnAttachStateChangeListener(this)
    }

    override fun onViewAttachedToWindow(view: View) {
        phoneChanges.register()
        ValueAnimator.registerDurationScaleChangeListener(onScaleChange)
    }

    override fun onViewDetachedFromWindow(view: View) {
        stop()
        phoneChanges.unregister()
        ValueAnimator.unregisterDurationScaleChangeListener(onScaleChange)
    }

    /** Something moves the [view] across the screen, which takes every frame the display has. */
    var hurried = false
        set(value) {
            if (field == value) return
            field = value
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) return
            view.requestedFrameRate = if (value) {
                View.REQUESTED_FRAME_RATE_CATEGORY_HIGH
            } else {
                View.REQUESTED_FRAME_RATE_CATEGORY_DEFAULT
            }
        }

    /** Also lets the display slow down to [rate], so nothing else in the [view] may move faster. */
    fun pace(rate: Int) {
        if (!hurried && Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            view.requestedFrameRate = even(rate)
        }
        next(rate)
    }

    fun next(rate: Int = FRAME_RATE) {
        // Android 17 can hold View.drawingTime a frame back, which would double the frame rate.
        val next = AnimationUtils.currentAnimationTimeMillis() +
            (MILLIS_PER_SECOND / even(rate)).toLong()
        if (!view.isShown || (scheduled && due <= next)) return
        stop()
        due = next
        val delay = next - VSYNC_LEAD_MS - SystemClock.uptimeMillis()
        view.postOnAnimationDelayed(this, delay.coerceAtLeast(0L))
        scheduled = true
    }

    private fun even(rate: Int): Float {
        // Display.refreshRate is lower while Android slows down the app, which would keep it slow.
        val refreshRate = view.display?.mode?.refreshRate ?: return rate.toFloat()
        return evenFrameRate(rate, refreshRate)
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
