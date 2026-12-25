package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityService.ScreenshotResult
import android.accessibilityservice.AccessibilityService.TakeScreenshotCallback
import android.graphics.Bitmap
import android.os.SystemClock
import android.view.Display
import io.jeph.apollo.assistant.AssistantSheet
import kotlin.coroutines.resume
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

private const val ATTEMPTS = 3
private const val SHEET_HIDES_MS = 1_000L

// Android never answers for a window that closes right before its picture is taken.
private const val SHOT_TAKES_MS = 1_000L

internal sealed interface Shot<out Frame> {
    class Taken<Frame>(val frame: Frame) : Shot<Frame>

    /** The app hides this window from pictures. */
    data object Secret : Shot<Nothing>

    data object Failed : Shot<Nothing>
}

/** Screenshots that the accessibility service takes. Their bitmaps are in graphics memory. */
internal class ServiceShots(
    private val service: AccessibilityService,
    scope: CoroutineScope,
    private val openSheet: () -> AssistantSheet?
) {
    private sealed interface Target {
        data object Screen : Target

        data class Window(val id: Int) : Target
    }

    private sealed interface Answer {
        class Taken(val result: ScreenshotResult) : Answer

        class Refused(val code: Int) : Answer
    }

    private val shots = SpacedShots(scope, SystemClock::uptimeMillis, ::take)

    suspend fun ofScreen(since: Long): Shot<Bitmap> = of(Target.Screen, since)

    suspend fun ofWindow(id: Int, since: Long): Shot<Bitmap> = of(Target.Window(id), since)

    private suspend fun of(target: Target, since: Long): Shot<Bitmap> =
        withContext(Dispatchers.Main.immediate) { shots.of(target, since) }

    private suspend fun take(target: Target): Shot<Bitmap> = when (target) {
        Target.Screen -> withoutSheet { shoot(target) }
        is Target.Window -> shoot(target)
    }

    /**
     * The sheet can't be retouched like the overlays, since Android doesn't list a window that has
     * a dialog in front of it, and much of it can be behind the sheet.
     */
    private suspend fun withoutSheet(shoot: suspend () -> Shot<Bitmap>): Shot<Bitmap> {
        val stage = openSheet()?.stage ?: return shoot()
        return try {
            val isHidden = withTimeoutOrNull(SHEET_HIDES_MS) {
                suspendCancellableCoroutine { waiting ->
                    stage.hideApollo { waiting.resume(true) }
                }
            }
            if (isHidden == true) shoot() else Shot.Failed
        } finally {
            stage.showApollo()
        }
    }

    private suspend fun shoot(target: Target): Shot<Bitmap> {
        var answer = answer(target)
        var attempts = 1
        while (answer.isTooEarly && attempts < ATTEMPTS) {
            delay(SHOT_INTERVAL_MS)
            answer = answer(target)
            attempts++
        }
        return when (answer) {
            is Answer.Taken -> answer.result.toShot()
            is Answer.Refused -> if (answer.isSecret) Shot.Secret else Shot.Failed
            null -> Shot.Failed
        }
    }

    private suspend fun answer(target: Target): Answer? =
        withTimeoutOrNull(SHOT_TAKES_MS) { request(target) }

    private suspend fun request(target: Target): Answer = suspendCancellableCoroutine { waiting ->
        val callback = object : TakeScreenshotCallback {
            override fun onSuccess(result: ScreenshotResult) =
                waiting.resume(Answer.Taken(result)) { _, _, _ -> result.hardwareBuffer.close() }

            override fun onFailure(errorCode: Int) = waiting.resume(Answer.Refused(errorCode))
        }
        val executor = service.mainExecutor
        when (target) {
            Target.Screen ->
                service.takeScreenshot(Display.DEFAULT_DISPLAY, executor, callback)

            is Target.Window ->
                service.takeScreenshotOfWindow(target.id, executor, callback)
        }
    }

    private fun ScreenshotResult.toShot(): Shot<Bitmap> = hardwareBuffer.use { buffer ->
        Bitmap.wrapHardwareBuffer(buffer, colorSpace)?.let { Shot.Taken(it) } ?: Shot.Failed
    }

    private val Answer?.isTooEarly
        get() = this is Answer.Refused &&
            code == AccessibilityService.ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT

    private val Answer.Refused.isSecret
        get() = code == AccessibilityService.ERROR_TAKE_SCREENSHOT_SECURE_WINDOW
}
