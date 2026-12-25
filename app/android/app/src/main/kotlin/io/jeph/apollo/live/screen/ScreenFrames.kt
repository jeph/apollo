package io.jeph.apollo.live.screen

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.Rect
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Surface
import android.view.WindowManager
import android.view.WindowMetrics
import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.PictureSize
import io.jeph.apollo.overlay.SAFE_AREA
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.FutureTask
import kotlin.math.ceil

// One is kept as the newest, one is taken in its place, and one is being filled.
private const val FRAMES = 3

/** Android turns the screen in an animation, in which the bubble is not yet in its place. */
private const val TURNED_AFTER_MS = 1000L

internal class OwnAreas(val areas: List<Rect>, val areMoving: Boolean)

/** What of Apollo is on the screen. Main thread only. */
internal fun interface OwnWindows {
    fun now(): OwnAreas
}

/**
 * Keeps the newest frame of the capture, already as small as a picture. Belongs to the thread of
 * [capture] from the first frame on.
 */
internal class ScreenFrames(
    context: Context,
    private val capture: Handler,
    private val own: OwnWindows,
    private val onFrame: () -> Unit,
    private val onTurned: (width: Int, height: Int) -> Unit
) : ScreenView {
    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val main = Handler(Looper.getMainLooper())
    private val encoder = Executors.newSingleThreadExecutor()
    private var reader: ImageReader? = null

    /**
     * Android draws into the last one until it has switched to the next, and would never recover
     * from finding it closed.
     */
    private val replaced = mutableListOf<ImageReader>()
    private var newest: Image? = null

    /** The picture of a sample has to cover the same areas as the sample. */
    private var sampled: Surroundings? = null

    /** The size on the screen of what is shared. */
    var content = Rect(windows.maximumWindowMetrics.bounds)
        private set
    val size get() = sharedPictureSize(content.width(), content.height())
    private var resizedAt = -TURNED_AFTER_MS
    private val isTurning get() = SystemClock.uptimeMillis() - resizedAt < TURNED_AFTER_MS

    fun open(width: Int, height: Int): Surface {
        newest?.close()
        newest = null
        reader?.let {
            replaced += it
            resizedAt = SystemClock.uptimeMillis()
        }
        content = Rect(0, 0, width, height)
        val opened =
            ImageReader.newInstance(size.width, size.height, PixelFormat.RGBA_8888, FRAMES)
        opened.setOnImageAvailableListener(::take, capture)
        reader = opened
        return opened.surface
    }

    private fun take(from: ImageReader) {
        val image = from.acquireLatestImage() ?: return
        if (from !== reader) return image.close()
        replaced.forEach(ImageReader::close)
        replaced.clear()
        newest?.close()
        newest = image
        onFrame()
    }

    /** Calls [onDone] once the last picture has been handed back to [capture]. */
    fun close(onDone: () -> Unit) {
        newest?.close()
        newest = null
        replaced.forEach(ImageReader::close)
        reader?.close()
        encoder.execute(onDone)
        encoder.shutdown()
    }

    override fun sample(): ScreenSample? {
        val around = if (isTurning) null else lookAround()
        if (around == null || around.own.areMoving) return null
        val bounds = around.screen.bounds
        if (around.isWholeScreen && bounds.width() != content.width()) {
            onTurned(bounds.width(), bounds.height())
        }
        sampled = around
        return newest?.let { sampleOf(it, around.covers()) }
    }

    /**
     * Waits for the main thread, the only one that may read views. No newer frame can be taken
     * meanwhile, so none shows Apollo where it isn't covered. The main thread must never wait for
     * this one.
     */
    private fun lookAround(): Surroundings {
        val reading = FutureTask { Surroundings(own.now(), windows.maximumWindowMetrics) }
        main.post(reading)
        return reading.get()
    }

    private fun sampleOf(image: Image, covers: List<PictureArea>): ScreenSample {
        val plane = image.planes.single()
        val pixels = plane.buffer.order(ByteOrder.LITTLE_ENDIAN)
        return ScreenSample.of(size, covers) { x, y ->
            brightnessOf(pixels.getInt(y * plane.rowStride + x * plane.pixelStride))
        }
    }

    override fun picture(onTaken: (ScreenLook) -> Unit) {
        val around = sampled ?: return
        val plane = newest?.planes?.single() ?: return
        val stride = plane.rowStride / plane.pixelStride
        val picture =
            ScreenPicture(plane.buffer, stride, size, around.covers(), around.betweenBars())
        encoder.execute {
            val look = picture.look()
            if (look != null) capture.post { onTaken(look) }
        }
    }

    private inner class Surroundings(val own: OwnAreas, val screen: WindowMetrics) {
        val isWholeScreen
            get() = screen.bounds.run {
                minOf(width(), height()) == minOf(content.width(), content.height()) &&
                    maxOf(width(), height()) == maxOf(content.width(), content.height())
            }

        /**
         * Android leaves Apollo's windows out of the picture of a single app, but one that fills
         * the screen can't be told from the whole screen.
         */
        fun covers(): List<PictureArea> =
            if (isWholeScreen) own.areas.map { it.inPicture(margin = 1) } else emptyList()

        /** Android also shows its bars over an app that blocks captures. */
        fun betweenBars(): PictureArea {
            val bars = screen.windowInsets.getInsetsIgnoringVisibility(SAFE_AREA)
            return Rect(
                bars.left,
                bars.top,
                content.width() - bars.right,
                content.height() - bars.bottom
            ).inPicture(margin = -1)
        }
    }

    private fun Rect.inPicture(margin: Int): PictureArea {
        val ratio = size.width.toFloat() / content.width()
        return PictureArea(
            (left * ratio).toInt() - margin,
            (top * ratio).toInt() - margin,
            ceil(right * ratio).toInt() + margin,
            ceil(bottom * ratio).toInt() + margin
        )
    }
}
