package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.accessibility.AccessibilityWindowInfo
import androidx.annotation.RequiresApi
import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.isBlack
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** Finds out whether apps keep their screen out of pictures. When in doubt, they do. */
@RequiresApi(Build.VERSION_CODES.S)
internal class ScreenSecrecy(
    private val service: AccessibilityService,
    private val shots: ServiceShots,
    private val reading: CoroutineDispatcher
) {
    suspend fun mayHideScreen(packages: Set<String>): Boolean {
        val since = SystemClock.uptimeMillis()
        return withContext(reading) {
            val windows = service.windows
            val shown = windows.filter { it.root?.packageName?.toString() in packages }
            shown.isEmpty() || shown.any { window ->
                val above = windows.filter { it.layer > window.layer }.map { it.bounds }
                val shot = shots.ofWindow(window.id, since)
                shot !is Shot.Taken || shot.frame.isHidden(window, above)
            }
        }
    }

    /** Android refuses to take a picture of a hidden window, but only blackens it on a display. */
    private fun Bitmap.isHidden(window: AccessibilityWindowInfo, covers: List<Rect>): Boolean {
        if (ServiceShots.seesSingleWindows) return false
        val picture = copy(Bitmap.Config.ARGB_8888, false)
        val area = window.bounds
        return picture == null ||
            !area.intersect(0, 0, picture.width, picture.height) ||
            picture.isBlackAround(covers, area)
    }
}

internal val AccessibilityWindowInfo.bounds get() = Rect().also(::getBoundsInScreen)

private fun Bitmap.isBlackAround(covers: List<Rect>, area: Rect): Boolean =
    isBlack(PictureArea(area.left, area.top, area.right, area.bottom)) { y, row ->
        getPixels(row, 0, row.size, area.left, y, row.size, 1)
        for (cover in covers.filter { y in it.top until it.bottom }) {
            val from = (cover.left - area.left).coerceIn(0, row.size)
            val to = (cover.right - area.left).coerceIn(from, row.size)
            row.fill(Color.BLACK, from, to)
        }
    }
