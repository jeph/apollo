package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityService.ScreenshotResult
import android.accessibilityservice.AccessibilityService.TakeScreenshotCallback
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.os.Build
import android.view.Display
import android.view.accessibility.AccessibilityWindowInfo
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresApi
import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.isBlack
import kotlin.coroutines.resume
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

// Android refuses pictures that follow another one within a third of a second.
private const val INTERVAL_MS = 350L
private const val ATTEMPTS = 3

/** Finds out whether apps keep their screen out of pictures. When in doubt, they do. */
@RequiresApi(Build.VERSION_CODES.S)
internal class ScreenSecrecy(
    private val service: AccessibilityService,
    private val reading: CoroutineDispatcher
) {
    private sealed interface Picture {
        class Taken(val result: ScreenshotResult) : Picture

        class Refused(val code: Int) : Picture
    }

    suspend fun mayHideScreen(packages: Set<String>): Boolean = withContext(reading) {
        val windows = service.windows
        val shown = windows.filter { it.root?.packageName?.toString() in packages }
        shown.isEmpty() || shown.any { window ->
            val above = windows.filter { it.layer > window.layer }.map { it.bounds }
            take(window)?.isHidden(window, above) != false
        }
    }

    private suspend fun take(window: AccessibilityWindowInfo): ScreenshotResult? {
        var picture = request(window)
        var attempts = 1
        while (picture.isTooEarly && attempts < ATTEMPTS) {
            delay(INTERVAL_MS)
            picture = request(window)
            attempts++
        }
        return (picture as? Picture.Taken)?.result
    }

    private val Picture.isTooEarly
        get() = this is Picture.Refused &&
            code == AccessibilityService.ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT

    private suspend fun request(window: AccessibilityWindowInfo): Picture =
        suspendCancellableCoroutine { waiting ->
            val callback = object : TakeScreenshotCallback {
                override fun onSuccess(result: ScreenshotResult) =
                    waiting.resume(Picture.Taken(result)) { _, _, _ ->
                        result.hardwareBuffer.close()
                    }

                override fun onFailure(errorCode: Int) = waiting.resume(Picture.Refused(errorCode))
            }
            val executor = service.mainExecutor
            if (seesSingleWindows) {
                service.takeScreenshotOfWindow(window.id, executor, callback)
            } else {
                service.takeScreenshot(Display.DEFAULT_DISPLAY, executor, callback)
            }
        }

    /** Android refuses to take a picture of a hidden window, but only blackens it on a display. */
    private fun ScreenshotResult.isHidden(
        window: AccessibilityWindowInfo,
        covers: List<Rect>
    ): Boolean = hardwareBuffer.use { buffer ->
        if (seesSingleWindows) return false
        val picture = Bitmap.wrapHardwareBuffer(buffer, colorSpace)
            ?.copy(Bitmap.Config.ARGB_8888, false) ?: return true
        val area = window.bounds
        val isInside = area.intersect(0, 0, picture.width, picture.height)
        !isInside || picture.isBlackAround(covers, area)
    }

    companion object {
        /** Older versions only picture the whole display, where a sheet's shadow hides blackness. */
        val seesSingleWindows
            @ChecksSdkIntAtLeast(api = Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
            get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE
    }
}

private val AccessibilityWindowInfo.bounds get() = Rect().also(::getBoundsInScreen)

private fun Bitmap.isBlackAround(covers: List<Rect>, area: Rect): Boolean =
    isBlack(PictureArea(area.left, area.top, area.right, area.bottom)) { y, row ->
        getPixels(row, 0, row.size, area.left, y, row.size, 1)
        for (cover in covers.filter { y in it.top until it.bottom }) {
            val from = (cover.left - area.left).coerceIn(0, row.size)
            val to = (cover.right - area.left).coerceIn(from, row.size)
            row.fill(Color.BLACK, from, to)
        }
    }
