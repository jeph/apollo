package io.jeph.apollo.assistant

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Rect
import android.view.View
import android.view.animation.LinearInterpolator
import android.view.animation.PathInterpolator
import androidx.core.view.isInvisible
import androidx.core.view.isVisible
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.OrbView

private const val TRAVEL_MS = 350L
private const val SHOW_MS = 120L
private const val AWAY_DROP = 58f
private const val AWAY_SCALE = 0.4f

// The bubble's slot in Dart's AssistantSheet in a new chat. It is this far from
// the left in a full row, and from the right in one without chats.
private const val FULL_ROW_SEAT = 38f
private const val EMPTY_ROW_SEAT = 99f
private const val SEAT_ABOVE_BOTTOM = 164f
private const val SEAT_DIAMETER = 52f

internal fun restingSeat(screen: Rect, density: Float, fromRight: Float?) = OrbPlace(
    maxOf(
        screen.left + FULL_ROW_SEAT * density,
        screen.right - (fromRight ?: EMPTY_ROW_SEAT) * density
    ),
    screen.bottom - SEAT_ABOVE_BOTTOM * density,
    SEAT_DIAMETER * density
)

/** The bubble while Flutter can't draw it: before it has started and after the sheet has closed. */
internal class SheetOrb(context: Context, orb: AssistantOrb) {
    private val density = context.resources.displayMetrics.density
    private val across = PathInterpolator(0.3f, 1.25f, 0.5f, 1f)
    private val along = PathInterpolator(0.35f, 1f, 0.4f, 1f)
    private var flight: ValueAnimator? = null
    private var towards: OrbEdge? = null
    private var current = OrbPlace(0f, 0f, 0f)
        set(value) {
            field = value
            view.invalidate()
        }

    val view: View = object : OrbView(context) {
        override val orb = orb
        override val seat get() = current
        override val edge get() = towards

        init {
            isInvisible = true
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        }
    }

    val place get() = current.takeIf { view.isVisible }

    /** Prepares a flight that [fly] starts. */
    fun appear(from: OrbPlace?, to: OrbPlace) {
        hold(from ?: to.away())
        if (from == null) {
            view.alpha = 0f
            view.animate().alpha(1f).setDuration(SHOW_MS).start()
        }
    }

    fun hold(place: OrbPlace) {
        stop()
        towards = null
        current = place
        view.alpha = 1f
        view.isVisible = true
    }

    fun freeze() = stop()

    fun hide() {
        stop()
        view.isInvisible = true
    }

    /** It already turns on its way to an [edge], and has hardly any of that left to do there. */
    fun fly(target: OrbPlace, edge: OrbEdge? = null, onEnd: () -> Unit = {}) {
        flight?.cancel()
        towards = edge
        val from = current
        flight = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = TRAVEL_MS
            interpolator = LinearInterpolator()
            addUpdateListener {
                val x = across.getInterpolation(it.animatedFraction)
                val y = along.getInterpolation(it.animatedFraction)
                current = OrbPlace(
                    from.centerX + (target.centerX - from.centerX) * x,
                    from.centerY + (target.centerY - from.centerY) * y,
                    from.diameter + (target.diameter - from.diameter) * y
                )
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    flight = null
                    current = target
                    onEnd()
                }
            })
            start()
        }
    }

    private fun stop() {
        view.animate().cancel()
        view.alpha = 1f
        flight?.removeAllListeners()
        flight?.cancel()
        flight = null
    }

    private fun OrbPlace.away() = OrbPlace(
        centerX,
        centerY + AWAY_DROP * density,
        diameter * AWAY_SCALE
    )
}
