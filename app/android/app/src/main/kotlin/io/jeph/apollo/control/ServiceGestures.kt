package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityService.GestureResultCallback
import android.accessibilityservice.GestureDescription
import android.accessibilityservice.GestureDescription.StrokeDescription
import android.graphics.Path
import android.view.ViewConfiguration
import io.jeph.apollo.control.GestureTiming.BETWEEN_TAPS_MS
import io.jeph.apollo.control.GestureTiming.DRAG_MS
import io.jeph.apollo.control.GestureTiming.DROP_MS
import io.jeph.apollo.control.GestureTiming.GLIDE_MS
import io.jeph.apollo.control.GestureTiming.PINCH_MS
import io.jeph.apollo.control.GestureTiming.SWIPE_MS
import io.jeph.apollo.control.GestureTiming.TAP_MS
import kotlin.coroutines.resume
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

private const val NOT_TOUCHED = "Android refused the gesture."

internal class ServiceGestures(private val service: AccessibilityService) {
    suspend fun touch(touch: Deed.Touch): Attempt = when (touch.manner) {
        TouchManner.TAP -> dispatch(hold(touch.from, TAP_MS))

        TouchManner.LONG_PRESS -> dispatch(hold(touch.from, holdMs))

        TouchManner.DOUBLE_TAP -> dispatch(
            hold(touch.from, TAP_MS),
            hold(touch.from, TAP_MS, startMs = TAP_MS + BETWEEN_TAPS_MS)
        )

        TouchManner.SWIPE -> dispatch(StrokeDescription(touch.path(), 0, SWIPE_MS))

        TouchManner.GLIDE -> glide(touch)

        TouchManner.DRAG -> drag(touch)
    }

    private suspend fun glide(touch: Deed.Touch): Attempt = withContext(NonCancellable) {
        val move = StrokeDescription(touch.path(), 0, GLIDE_MS, true)
        val moved = dispatch(move)
        if (moved != Attempt.Done) return@withContext moved
        dispatch(move.continueStroke(at(touch.to), 0, DROP_MS, false))
    }

    /** Lets go of what it drags when it is cancelled, or the finger would stay on the screen. */
    private suspend fun drag(touch: Deed.Touch): Attempt {
        val session = currentCoroutineContext()
        return withContext(NonCancellable) {
            val grab = StrokeDescription(at(touch.from), 0, holdMs, true)
            val grabbed = dispatch(grab)
            if (grabbed != Attempt.Done) return@withContext grabbed
            if (!session.isActive) {
                return@withContext dispatch(grab.continueStroke(at(touch.from), 0, TAP_MS, false))
            }
            val move = grab.continueStroke(touch.path(), 0, DRAG_MS, true)
            val moved = dispatch(move)
            if (moved != Attempt.Done) return@withContext Attempt.Disturbed
            dispatch(move.continueStroke(at(touch.to), 0, DROP_MS, false))
        }
    }

    /** Lets go when it is cancelled, or the fingers would stay on the screen. */
    suspend fun pinch(pinch: Deed.Pinch): Attempt = withContext(NonCancellable) {
        val moves = pinch.fingers.map { StrokeDescription(it.path(), 0, PINCH_MS, true) }
        val moved = dispatch(*moves.toTypedArray())
        if (moved != Attempt.Done) return@withContext moved
        val rests = moves.zip(pinch.fingers) { move, finger ->
            move.continueStroke(at(finger.last()), 0, DROP_MS, false)
        }
        dispatch(*rests.toTypedArray())
    }

    private suspend fun dispatch(vararg strokes: StrokeDescription): Attempt =
        suspendCancellableCoroutine { waiting ->
            val callback = object : GestureResultCallback() {
                override fun onCompleted(gesture: GestureDescription) = waiting.resume(Attempt.Done)

                override fun onCancelled(gesture: GestureDescription) =
                    waiting.resume(Attempt.Disturbed)
            }
            val gesture = GestureDescription.Builder()
                .apply { strokes.forEach(::addStroke) }
                .build()
            if (!service.dispatchGesture(gesture, callback, null)) {
                waiting.resume(Attempt.Refused(NOT_TOUCHED))
            }
        }
}

/** How long a finger stays down for a long press. */
internal val holdMs get() = ViewConfiguration.getLongPressTimeout() + GestureTiming.HOLD_MARGIN_MS

internal fun List<ScreenPoint>.path() = at(first()).also { path ->
    drop(1).forEach { path.lineTo(it.x.toFloat(), it.y.toFloat()) }
}

private fun hold(point: ScreenPoint, durationMs: Long, startMs: Long = 0) =
    StrokeDescription(at(point), startMs, durationMs)

private fun at(point: ScreenPoint) = Path().apply { moveTo(point.x.toFloat(), point.y.toFloat()) }

private fun Deed.Touch.path() = at(from).apply { lineTo(to.x.toFloat(), to.y.toFloat()) }
