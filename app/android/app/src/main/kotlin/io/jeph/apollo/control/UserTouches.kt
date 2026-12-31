package io.jeph.apollo.control

import android.content.Context
import android.os.SystemClock
import android.view.MotionEvent
import android.view.WindowManager

/** Notices when the user touches another app, and not when Apollo does. */
internal class UserTouches(
    context: Context,
    windows: WindowManager,
    private val apollo: () -> List<ScreenArea>,
    private val isSheetOpen: () -> Boolean,
    private val onTouched: () -> Unit
) {
    /** Tell it when a gesture or click of Apollo starts and ends, or it counts as the user's. */
    val ownGesture = OwnGesture(SystemClock::uptimeMillis)
    private val touches = TouchWatch(context, windows, ::touched)

    fun watch(on: Boolean) = touches.watch(on)

    private fun touched(event: MotionEvent) {
        if (isSheetOpen()) return
        // Android only tells where a touch was if it was on another window of Apollo.
        val onApollo = apollo().any { it.contains(event.rawX.toInt(), event.rawY.toInt()) }
        // Android gives gestures and clicks of accessibility services no tool, unlike fingers.
        val isOwn = event.getToolType(0) == MotionEvent.TOOL_TYPE_UNKNOWN &&
            ownGesture.made(event.eventTime)
        if (!onApollo && !isOwn) onTouched()
    }
}
