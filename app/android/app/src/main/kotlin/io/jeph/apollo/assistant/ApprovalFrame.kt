package io.jeph.apollo.assistant

import android.content.Context
import android.os.Build
import android.os.SystemClock
import android.view.MotionEvent
import android.view.ViewGroup
import android.widget.FrameLayout

private const val PAUSE_MS = 1_000L
internal const val RESTING_ALPHA = 0.45f
private const val WAKE_MS = 150L

private val COVERED = MotionEvent.FLAG_WINDOW_IS_OBSCURED or
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED
    } else {
        0
    }

/** Lets only touches through that the user can have meant for what it shows. */
internal class ApprovalFrame(context: Context) : FrameLayout(context) {
    var onCovered: () -> Unit = {}
    private val pause = TouchPause(PAUSE_MS)
    private var content: ApprovalContent? = null

    init {
        // Focusing a text field for Hermes makes Android highlight whatever has focus.
        descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
        isMotionEventSplittingEnabled = false
    }

    fun show(content: ApprovalContent) {
        this.content = content
        removeAllViews()
        addView(content.view)
        rest()
    }

    fun rest() {
        pause.start(SystemClock.uptimeMillis())
        val choices = content?.choices ?: return
        choices.animate().cancel()
        choices.alpha = RESTING_ALPHA
        choices.animate().alpha(1f).setStartDelay(PAUSE_MS).setDuration(WAKE_MS).start()
    }

    /** Runs [action] unless what is shown has only just changed. */
    fun choose(action: () -> Unit) {
        if (!pause.isOver(SystemClock.uptimeMillis())) return
        rest()
        action()
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        val pressed = event.actionMasked == MotionEvent.ACTION_DOWN
        if (!isMeant(event)) event.action = MotionEvent.ACTION_CANCEL
        if (pressed && !pause.isOver(event.downTime)) rest()
        return super.dispatchTouchEvent(event)
    }

    private fun isMeant(event: MotionEvent): Boolean {
        val isCovered = content?.isWhole == true && event.flags and COVERED != 0
        if (isCovered) post(onCovered)
        // Accessibility services, with which Hermes controls the phone, touch without a tool.
        val isTouch = event.getToolType(0) != MotionEvent.TOOL_TYPE_UNKNOWN
        // It is only transparent while Android takes a picture of the screen.
        return isTouch && !isCovered && alpha != 0f && pause.isOver(event.downTime)
    }
}
