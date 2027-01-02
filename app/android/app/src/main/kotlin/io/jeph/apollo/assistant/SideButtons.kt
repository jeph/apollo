package io.jeph.apollo.assistant

import android.content.Context
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.View
import android.view.View.MeasureSpec
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import androidx.core.view.ViewCompat
import io.jeph.apollo.R
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.overlay.floatingWindow
import io.jeph.apollo.overlay.tryToAdd
import kotlin.math.roundToInt

private const val FOLDING_MS = 160L
private const val FOLDED_SCALE = 0.3f

/** The buttons that unfold out of the bubble. A touch elsewhere folds them back into it. */
internal class SideButtons(
    private val context: Context,
    private val onGesture: (BubbleGesture) -> Unit,
    private val onClose: () -> Unit
) {
    private data class Look(val buttons: List<SideButton>, val dark: Boolean, val onRight: Boolean)

    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val panel = LinearLayout(context).apply { layoutDirection = View.LAYOUT_DIRECTION_LTR }
    private val frame = object : FrameLayout(context) {
        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            // The window is only transparent while Android takes a picture of the screen.
            if (alpha == 0f || folding) return true
            if (event.actionMasked == MotionEvent.ACTION_OUTSIDE) {
                closedBy = event.downTime
                onClose()
            } else if (!super.dispatchTouchEvent(event)) {
                onClose()
            }
            return true
        }
    }.apply { addView(panel) }
    private val params = floatingWindow().apply {
        flags = flags or WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH
    }
    private val windowName
        get() = context.getString(R.string.live_buttons_window, context.agentName)
    private var shown: Look? = null
    private var folding = false

    /** When the touch elsewhere began that closed the buttons. */
    var closedBy: Long? = null
        private set
    val window get() = frame.takeIf { it.isAttachedToWindow }

    /** The first of the [buttons] gets closest to the bubble. */
    fun show(buttons: List<SideButton>, dark: Boolean, spot: CardSpot) {
        val look = Look(buttons, dark, spot.onRight)
        if (shown != look) render(look)
        place(spot)
        if (frame.parent != null) {
            windows.updateViewLayout(frame, params)
            if (folding) unfold()
            return
        }
        frame.alpha = spot.alpha
        params.title = windowName
        if (!windows.tryToAdd(frame, params)) return
        panel.scaleX = FOLDED_SCALE
        panel.scaleY = FOLDED_SCALE
        panel.alpha = 0f
        unfold()
    }

    private fun place(spot: CardSpot) {
        val room = spot.room(context.resources.displayMetrics.density)
        frame.measure(
            MeasureSpec.makeMeasureSpec(room.width, MeasureSpec.AT_MOST),
            MeasureSpec.makeMeasureSpec(room.maxHeight, MeasureSpec.AT_MOST)
        )
        val bubble = spot.bubble.centerY.roundToInt() - spot.area.top
        params.width = frame.measuredWidth
        params.height = frame.measuredHeight
        params.x = room.left(spot.onRight, params.width)
        params.y = room.top(bubble - params.height / 2, params.height)
        panel.pivotX = if (spot.onRight) params.width.toFloat() else 0f
        panel.pivotY = (bubble - params.y).toFloat()
    }

    private fun render(look: Look) {
        shown = look
        panel.removeAllViews()
        val inflater = LayoutInflater.from(context.themed(look.dark))
        val fromLeft = if (look.onRight) look.buttons.asReversed() else look.buttons
        fromLeft.forEach { panel.addView(inflater.button(it)) }
        ViewCompat.setAccessibilityPaneTitle(frame, windowName)
    }

    private fun LayoutInflater.button(button: SideButton) =
        (inflate(R.layout.live_icon_button, panel, false) as ImageButton).apply {
            contentDescription = button.label
            setImageResource(button.icon)
            imageTintList = context.getColorStateList(button.kind.tint)
            isActivated = button.isOn
            setOnClickListener {
                onClose()
                onGesture(button.kind.gesture)
            }
        }

    private fun unfold() {
        folding = false
        panel.animate().cancel()
        panel.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(FOLDING_MS)
    }

    fun fold() {
        if (frame.parent == null || folding) return
        folding = true
        panel.animate()
            .scaleX(FOLDED_SCALE)
            .scaleY(FOLDED_SCALE)
            .alpha(0f)
            .setDuration(FOLDING_MS)
            .withEndAction(::hide)
    }

    fun hide() {
        folding = false
        shown = null
        panel.animate().cancel()
        if (frame.parent != null) windows.removeViewImmediate(frame)
        panel.removeAllViews()
    }
}
