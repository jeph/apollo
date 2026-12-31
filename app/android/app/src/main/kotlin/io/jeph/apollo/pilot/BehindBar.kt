package io.jeph.apollo.pilot

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.os.SystemClock
import androidx.core.graphics.createBitmap
import io.jeph.apollo.control.CameraParts
import io.jeph.apollo.control.Patch
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.Shot
import io.jeph.apollo.control.behind
import io.jeph.apollo.control.retouched
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Finds out what Pilot's bar covers, so that Skydive sees the app there instead. */
internal class BehindBar(
    private val camera: CameraParts<Bitmap>,
    private val picture: PictureFrame,
    private val display: () -> ScreenArea,
    private val bar: () -> ScreenArea?,
    private val onSeen: (Strip?) -> Unit
) {
    private val changes = Channel<Unit>(Channel.CONFLATED)

    /** On any thread. */
    fun screenChanged() {
        val _ = changes.trySend(Unit)
    }

    fun watch(scope: CoroutineScope) = scope.launch {
        for (change in changes) onSeen(bar()?.let { lookBehind(it) })
    }

    private suspend fun lookBehind(bar: ScreenArea): Strip? {
        val display = display()
        val since = SystemClock.uptimeMillis()
        val patch = camera.behind(bar, since)
        val screen = camera.screen(since)
        if (patch == null || screen !is Shot.Taken) return null
        return withContext(Dispatchers.Default) { screen.frame.strip(patch, display) }
    }

    private fun Bitmap.strip(patch: Patch<Bitmap>, display: ScreenArea): Strip? {
        val retouched = retouched(listOf(patch)) ?: return null
        val place = picture.around(patch.area, display)
        val strip = createBitmap(place.width, place.height)
        with(Canvas(strip)) {
            translate(picture.left(display) - place.left, picture.top(display) - place.top)
            scale(picture.scale(display), picture.scale(display))
            drawBitmap(retouched, 0f, 0f, Paint(Paint.FILTER_BITMAP_FLAG))
        }
        val pixels = IntArray(place.width * place.height)
        strip.getPixels(pixels, 0, place.width, 0, 0, place.width, place.height)
        retouched.recycle()
        strip.recycle()
        return Strip(place, pixels)
    }
}
