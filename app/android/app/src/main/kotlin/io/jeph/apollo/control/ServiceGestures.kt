package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityService.GestureResultCallback
import android.accessibilityservice.GestureDescription
import android.accessibilityservice.GestureDescription.StrokeDescription
import android.graphics.Path
import android.os.Build
import android.view.ViewConfiguration
import androidx.annotation.RequiresApi
import kotlin.coroutines.resume
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

private const val TAP_MS = 60L
private const val BETWEEN_TAPS_MS = 100L
private const val HOLD_MARGIN_MS = 300L
private const val SWIPE_MS = 400L
private const val DRAG_MS = 900L
private const val DROP_MS = 200L
private const val NOT_TOUCHED = "Android refused the gesture."

@RequiresApi(Build.VERSION_CODES.S)
internal class ServiceGestures(private val service: AccessibilityService) {
    private val holdMs get() = ViewConfiguration.getLongPressTimeout() + HOLD_MARGIN_MS

    suspend fun touch(touch: Deed.Touch): Attempt = when (touch.manner) {
        TouchManner.TAP -> dispatch(hold(touch.from, TAP_MS))

        TouchManner.LONG_PRESS -> dispatch(hold(touch.from, holdMs))

        TouchManner.DOUBLE_TAP -> dispatch(
            hold(touch.from, TAP_MS),
            hold(touch.from, TAP_MS, startMs = TAP_MS + BETWEEN_TAPS_MS)
        )

        TouchManner.SWIPE -> dispatch(StrokeDescription(touch.path(), 0, SWIPE_MS))

        TouchManner.DRAG -> drag(touch)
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

private fun hold(point: ScreenPoint, durationMs: Long, startMs: Long = 0) =
    StrokeDescription(at(point), startMs, durationMs)

private fun at(point: ScreenPoint) = Path().apply { moveTo(point.x.toFloat(), point.y.toFloat()) }

private fun Deed.Touch.path() = at(from).apply { lineTo(to.x.toFloat(), to.y.toFloat()) }
