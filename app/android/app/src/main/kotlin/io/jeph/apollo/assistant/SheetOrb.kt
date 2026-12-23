package io.jeph.apollo.assistant

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.view.MotionEvent
import android.view.View
import android.view.animation.LinearInterpolator
import android.view.animation.PathInterpolator
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.FrameLoop

private const val TRAVEL_MS = 500L
private const val SHOW_MS = 120L
private const val LEAVE_MS = 300L
private const val UNSEATED_MS = 100L
private const val AWAY_DROP = 58f
private const val AWAY_SCALE = 0.4f

internal class SheetOrb(context: Context, private val orb: AssistantOrb, onTap: () -> Unit) {
    private val density = context.resources.displayMetrics.density
    private val across = PathInterpolator(0.3f, 1.25f, 0.5f, 1f)
    private val along = PathInterpolator(0.35f, 1f, 0.4f, 1f)
    private var seat: OrbSeat? = null
    private var flight: ValueAnimator? = null
    var place = OrbPlace(0f, 0f, 0f)
        private set(value) {
            field = value
            view.invalidate()
        }

    val view: View = object : View(context) {
        private val frames = FrameLoop(this)

        init {
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
            setOnClickListener { onTap() }
            isFocusable = false
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            orb.draw(canvas, place, drawingTime, frames)
        }

        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            val starts = event.actionMasked == MotionEvent.ACTION_DOWN
            if (starts && !(isEnabled && place.contains(event.x, event.y))) return false
            return super.dispatchTouchEvent(event)
        }

        override fun onScreenStateChanged(screenState: Int) {
            super.onScreenStateChanged(screenState)
            frames.screenChanged(screenState)
        }

        override fun onVisibilityAggregated(isVisible: Boolean) {
            super.onVisibilityAggregated(isVisible)
            if (isVisible) invalidate() else frames.stop()
        }

        override fun onDetachedFromWindow() {
            frames.detached()
            super.onDetachedFromWindow()
        }
    }

    fun enter(from: OrbPlace?, rest: OrbPlace, stale: OrbPlace?) {
        val next = OrbSeat(rest, stale)
        seat = next
        view.isEnabled = true
        if (from == null) view.alpha = 0f
        fade(1f, SHOW_MS)
        place = from ?: rest.away()
        prepareFlight({ next.place }) {}
    }

    fun takeSeat() {
        flight?.start()
    }

    fun follow(reported: OrbPlace?) {
        val seat = seat ?: return
        val wasHidden = seat.hidden
        seat.report(reported)
        if (seat.hidden != wasHidden) {
            view.isEnabled = !seat.hidden
            fade(if (seat.hidden) 0f else 1f, SHOW_MS, if (seat.settled) 0 else UNSEATED_MS)
        }
        if (flight == null) place = seat.place
    }

    fun leave(dock: OrbPlace?, onEnd: () -> Unit) {
        view.isEnabled = false
        if (dock == null) fade(0f, LEAVE_MS) else fade(1f, SHOW_MS)
        val target = dock ?: place.away()
        prepareFlight({ target }, onEnd)
        takeSeat()
    }

    fun stop() {
        view.animate().cancel()
        flight?.removeAllListeners()
        flight?.cancel()
        flight = null
    }

    private fun fade(alpha: Float, duration: Long, delay: Long = 0) {
        view.animate().alpha(alpha).setDuration(duration).setStartDelay(delay).start()
    }

    private fun prepareFlight(target: () -> OrbPlace, onEnd: () -> Unit) {
        flight?.removeAllListeners()
        flight?.cancel()
        val from = place
        flight = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = TRAVEL_MS
            interpolator = LinearInterpolator()
            addUpdateListener {
                val to = target()
                val x = across.getInterpolation(it.animatedFraction)
                val y = along.getInterpolation(it.animatedFraction)
                place = OrbPlace(
                    from.centerX + (to.centerX - from.centerX) * x,
                    from.centerY + (to.centerY - from.centerY) * y,
                    from.diameter + (to.diameter - from.diameter) * y
                )
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    flight = null
                    place = target()
                    onEnd()
                }
            })
        }
    }

    private fun OrbPlace.away() = OrbPlace(
        centerX,
        centerY + AWAY_DROP * density,
        diameter * AWAY_SCALE
    )
}
