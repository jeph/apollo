package io.jeph.apollo.control

import android.graphics.Rect
import android.os.Build
import androidx.annotation.RequiresApi
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

private const val FINGER = 24

@RequiresApi(Build.VERSION_CODES.S)
internal class ServiceDisplay(private val overlay: ControlOverlay) : ControlDisplay {
    override fun showStep(text: String) = overlay.showStep(text)

    override fun showPaused() = overlay.showPaused()

    override fun hide() = overlay.hide()

    override fun watchTouches(on: Boolean) = overlay.touches.watch(on)

    override suspend fun ask(question: Question): Answer = suspendCancellableCoroutine { waiting ->
        overlay.ask(question) { waiting.resume(it) }
        waiting.invokeOnCancellation { overlay.cancelQuestion() }
    }

    override suspend fun clear(point: ScreenPoint): Boolean {
        val target =
            Rect(point.x - FINGER, point.y - FINGER, point.x + FINGER, point.y + FINGER)
        val hasMoved = withTimeoutOrNull(ControlTiming.OVERLAY_MOVES_MS) {
            suspendCancellableCoroutine { waiting ->
                overlay.moveAwayFrom(target) { waiting.resume(true) }
            }
        }
        return hasMoved == true && overlay.bounds?.contains(point.x, point.y) != true
    }
}
