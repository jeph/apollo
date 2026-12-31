package io.jeph.apollo.pilot

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Picture
import android.os.SystemClock
import androidx.core.graphics.withClip
import io.jeph.apollo.control.CameraParts
import io.jeph.apollo.control.Patch
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.Shot
import io.jeph.apollo.control.behind
import io.jeph.apollo.control.drawCentred
import io.jeph.apollo.control.retouched
import io.jeph.apollo.control.toRect
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Finds out what Apollo's own windows cover, so that Skydive sees the app there instead. */
internal class BehindApollo(
    private val camera: CameraParts<Bitmap>,
    private val picture: PictureFrame,
    private val display: () -> ScreenArea,
    private val hiding: () -> List<ScreenArea>,
    private val onSeen: (List<Cover>) -> Unit
) {
    private val changes = Channel<Unit>(Channel.CONFLATED)

    /** On any thread. */
    fun screenChanged() {
        val _ = changes.trySend(Unit)
    }

    fun watch(scope: CoroutineScope) = scope.launch {
        for (change in changes) onSeen(lookBehind(display()))
    }

    private suspend fun lookBehind(display: ScreenArea): List<Cover> {
        val areas = hiding().map { it.within(display) }.filterNot { it.isEmpty }
        val since = SystemClock.uptimeMillis()
        val patches = camera.behind(areas, since)
        val covers = withContext(Dispatchers.Default) {
            patches.map { patch -> cover(patch.area, display) { drawLayers(patch) } }
        }
        // The wallpaper belongs to no window, so it takes a picture of the whole screen.
        val screen = if (covers.all { it.bitmap.isOpaque }) null else camera.screen(since)
        val whole = (screen as? Shot.Taken)?.frame ?: return covers
        return withContext(Dispatchers.Default) { whole.covers(patches, display) } ?: covers
    }

    private fun Bitmap.covers(patches: List<Patch<Bitmap>>, display: ScreenArea): List<Cover>? {
        val screen = retouched(patches) ?: return null
        val covers = patches.map { patch ->
            cover(patch.area, display) { drawBitmap(screen, 0f, 0f, SMOOTH) }
        }
        screen.recycle()
        return covers
    }

    /** Only reads this small part back from graphics memory. */
    private fun cover(area: ScreenArea, display: ScreenArea, draw: Canvas.() -> Unit): Cover {
        val place = picture.around(area, display)
        val drawing = Picture()
        with(drawing.beginRecording(place.width, place.height)) {
            translate(picture.left(display) - place.left, picture.top(display) - place.top)
            scale(picture.scale(display), picture.scale(display))
            translate(-display.left.toFloat(), -display.top.toFloat())
            draw()
        }
        drawing.endRecording()
        return Cover(
            place,
            Bitmap.createBitmap(drawing, place.width, place.height, Bitmap.Config.ARGB_8888)
        )
    }

    private fun Canvas.drawLayers(patch: Patch<Bitmap>) =
        patch.layers.forEach { drawCentred(it.frame, it.area, SMOOTH) }

    private companion object {
        val SMOOTH = Paint(Paint.FILTER_BITMAP_FLAG)
    }
}

private val Bitmap.isOpaque get() = pixels().all { Color.alpha(it) == OPAQUE }

private const val OPAQUE = 255
