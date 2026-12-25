package io.jeph.apollo.live.screen

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.Rect
import android.media.Image
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Surface
import android.view.WindowManager
import androidx.annotation.RequiresApi
import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.PictureSize
import io.jeph.apollo.overlay.SAFE_AREA
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.ceil

// One is kept as the newest, one is taken in its place, and one is being filled.
private const val FRAMES = 3

/** Android turns the screen in an animation, in which the bubble is not yet in its place. */
private const val TURNED_AFTER_MS = 1000L

/** What of Apollo is on the screen. */
internal interface OwnWindows {
    val areas: List<Rect>
    val areMoving: Boolean
}

/** Keeps the newest frame of the capture, already as small as a picture. Main thread only. */
@RequiresApi(Build.VERSION_CODES.S)
internal class ScreenFrames(
    context: Context,
    private val own: OwnWindows,
    private val onFrame: () -> Unit,
    private val onTurned: (width: Int, height: Int) -> Unit
) : ScreenView {
    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val main = Handler(Looper.getMainLooper())
    private val encoder = Executors.newSingleThreadExecutor()
    private val screen get() = windows.maximumWindowMetrics
    private var reader: ImageReader? = null

    /**
     * Android draws into the last one until it has switched to the next, and would never recover
     * from finding it closed.
     */
    private val replaced = mutableListOf<ImageReader>()
    private var newest: Image? = null

    /** The size on the screen of what is shared. */
    var content = Rect(screen.bounds)
        private set
    val size get() = sharedPictureSize(content.width(), content.height())
    private val isWholeScreen
        get() = screen.bounds.run {
            minOf(width(), height()) == minOf(content.width(), content.height()) &&
                maxOf(width(), height()) == maxOf(content.width(), content.height())
        }

    /** Before Android 14 the capture doesn't tell when it gets another size. */
    private val hasTurned
        get() = screen.bounds.width() != content.width() &&
            (isWholeScreen || Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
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
        opened.setOnImageAvailableListener(::take, main)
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

    fun close() {
        newest?.close()
        newest = null
        replaced.forEach(ImageReader::close)
        reader?.close()
        encoder.shutdown()
    }

    override fun sample(): ScreenSample? {
        val isSettled = !isTurning && !own.areMoving
        if (isSettled && hasTurned) onTurned(screen.bounds.width(), screen.bounds.height())
        return newest?.takeIf { isSettled }?.let(::sampleOf)
    }

    private fun sampleOf(image: Image): ScreenSample {
        val plane = image.planes.single()
        val pixels = plane.buffer.order(ByteOrder.LITTLE_ENDIAN)
        return ScreenSample.of(size, covers()) { x, y ->
            brightnessOf(pixels.getInt(y * plane.rowStride + x * plane.pixelStride))
        }
    }

    override fun picture(onTaken: (ScreenLook) -> Unit) {
        val plane = newest?.planes?.single() ?: return
        val stride = plane.rowStride / plane.pixelStride
        val picture = ScreenPicture(plane.buffer, stride, size, covers(), betweenBars())
        encoder.execute {
            val look = picture.look()
            if (look != null) main.post { onTaken(look) }
        }
    }

    /**
     * Android leaves Apollo's windows out of the picture of a single app, but one that fills the
     * screen can't be told from the whole screen.
     */
    private fun covers(): List<PictureArea> =
        if (isWholeScreen) own.areas.map { it.inPicture(margin = 1) } else emptyList()

    /** Android also shows its bars over an app that blocks captures. */
    private fun betweenBars(): PictureArea {
        val bars = screen.windowInsets.getInsetsIgnoringVisibility(SAFE_AREA)
        return Rect(
            bars.left,
            bars.top,
            content.width() - bars.right,
            content.height() - bars.bottom
        ).inPicture(margin = -1)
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
