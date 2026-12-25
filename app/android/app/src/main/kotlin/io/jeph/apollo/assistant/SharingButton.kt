package io.jeph.apollo.assistant

import android.annotation.SuppressLint
import android.content.Context
import android.util.Log
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.View.MeasureSpec
import android.view.WindowManager
import android.view.accessibility.AccessibilityManager
import android.widget.Button
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import io.jeph.apollo.R
import io.jeph.apollo.overlay.OVERLAY_TYPE
import io.jeph.apollo.overlay.fitSafeArea
import io.jeph.apollo.overlay.floatingWindow
import io.jeph.apollo.overlay.useAppFont
import kotlin.math.roundToInt

private const val SHOWN_MS = 5_000

/** Starts or stops sharing the screen, or says why that failed. It goes away on a touch elsewhere, or by itself. */
internal class SharingButton(
    private val context: Context,
    private val onGesture: (BubbleGesture) -> Unit,
    private val onLeft: () -> Unit
) {
    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val accessibility =
        requireNotNull(context.getSystemService(AccessibilityManager::class.java))
    private val leave = Runnable { onLeft() }
    private val frame = object : FrameLayout(context) {
        // A touch elsewhere is not a click on the button.
        @SuppressLint("ClickableViewAccessibility")
        override fun onTouchEvent(event: MotionEvent): Boolean {
            if (event.actionMasked == MotionEvent.ACTION_OUTSIDE) onLeft()
            return true
        }

        // The window is only transparent while Android takes a picture of the screen.
        override fun onInterceptTouchEvent(event: MotionEvent) = alpha == 0f
    }
    private val params = floatingWindow(OVERLAY_TYPE).apply {
        title = context.getString(R.string.live_sharing_window)
        flags = flags or WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH
    }
    private var shown: Pair<SharingOffer, Boolean>? = null
    val window get() = frame.takeIf { it.isAttachedToWindow }

    fun show(offer: SharingOffer, dark: Boolean, spot: CardSpot) {
        val room = CardRoom(
            spot.area.width(),
            spot.area.height(),
            context.resources.displayMetrics.density
        )
        if (shown != offer to dark) {
            render(offer, dark)
            shown = offer to dark
        }
        frame.measure(
            MeasureSpec.makeMeasureSpec(room.width, MeasureSpec.AT_MOST),
            MeasureSpec.makeMeasureSpec(room.maxHeight, MeasureSpec.AT_MOST)
        )
        val wanted = spot.bubble.centerY.roundToInt() - spot.area.top - frame.measuredHeight / 2
        params.width = frame.measuredWidth
        params.height = frame.measuredHeight
        params.x = room.left(spot.onRight, params.width)
        params.y = room.top(wanted, params.height)
        params.fitSafeArea()
        if (frame.parent != null) return windows.updateViewLayout(frame, params)
        frame.alpha = spot.alpha
        try {
            windows.addView(frame, params)
        } catch (error: WindowManager.BadTokenException) {
            Log.w("SharingButton", "Android rejected the window", error)
        }
    }

    private fun render(offer: SharingOffer, dark: Boolean) {
        frame.removeAllViews()
        val button = LayoutInflater.from(context.themed(dark))
            .inflate(R.layout.live_sharing_button, frame, false) as Button
        button.text = offer.label
        button.setCompoundDrawablesRelativeWithIntrinsicBounds(offer.icon, 0, 0, 0)
        button.useAppFont("SemiBold")
        button.setOnClickListener {
            onLeft()
            offer.gesture?.let(onGesture)
        }
        frame.addView(button)
        ViewCompat.setAccessibilityPaneTitle(frame, offer.label)
        frame.removeCallbacks(leave)
        frame.postDelayed(leave, shownMs)
    }

    /** People who need more time for it have told Android so. */
    private val shownMs: Long
        get() {
            val content = AccessibilityManager.FLAG_CONTENT_TEXT or
                AccessibilityManager.FLAG_CONTENT_CONTROLS
            return accessibility.getRecommendedTimeoutMillis(SHOWN_MS, content).toLong()
        }

    fun hide() {
        shown = null
        frame.removeCallbacks(leave)
        if (frame.parent != null) windows.removeViewImmediate(frame)
        frame.removeAllViews()
    }
}
