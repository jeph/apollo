package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityService.ScreenshotResult
import android.accessibilityservice.AccessibilityService.TakeScreenshotCallback
import android.graphics.Bitmap
import android.os.Build
import android.os.SystemClock
import android.view.Display
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresApi
import kotlin.coroutines.resume
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

private const val ATTEMPTS = 3

internal sealed interface Shot<out Frame> {
    class Taken<Frame>(val frame: Frame) : Shot<Frame>

    /** The app hides this window from pictures. */
    data object Secret : Shot<Nothing>

    data object Failed : Shot<Nothing>
}

/** Screenshots that the accessibility service takes. Their bitmaps are in graphics memory. */
@RequiresApi(Build.VERSION_CODES.S)
internal class ServiceShots(private val service: AccessibilityService, scope: CoroutineScope) {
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

    private suspend fun take(target: Target): Shot<Bitmap> {
        var answer = request(target)
        var attempts = 1
        while (answer.isTooEarly && attempts < ATTEMPTS) {
            delay(SHOT_INTERVAL_MS)
            answer = request(target)
            attempts++
        }
        return when (answer) {
            is Answer.Taken -> answer.result.toShot()
            is Answer.Refused -> if (answer.isSecret) Shot.Secret else Shot.Failed
        }
    }

    private suspend fun request(target: Target): Answer = suspendCancellableCoroutine { waiting ->
        val callback = object : TakeScreenshotCallback {
            override fun onSuccess(result: ScreenshotResult) =
                waiting.resume(Answer.Taken(result)) { _, _, _ -> result.hardwareBuffer.close() }

            override fun onFailure(errorCode: Int) = waiting.resume(Answer.Refused(errorCode))
        }
        val executor = service.mainExecutor
        if (target is Target.Window && seesSingleWindows) {
            service.takeScreenshotOfWindow(target.id, executor, callback)
        } else {
            service.takeScreenshot(Display.DEFAULT_DISPLAY, executor, callback)
        }
    }

    private fun ScreenshotResult.toShot(): Shot<Bitmap> = hardwareBuffer.use { buffer ->
        Bitmap.wrapHardwareBuffer(buffer, colorSpace)?.let { Shot.Taken(it) } ?: Shot.Failed
    }

    private val Answer.isTooEarly
        get() = this is Answer.Refused &&
            code == AccessibilityService.ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT

    private val Answer.Refused.isSecret
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            code == AccessibilityService.ERROR_TAKE_SCREENSHOT_SECURE_WINDOW

    companion object {
        /** Older versions only picture the whole screen, where a sheet's shadow hides blackness. */
        val seesSingleWindows
            @ChecksSdkIntAtLeast(api = Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
            get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE
    }
}
