package io.jeph.apollo.assistant

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.Insets
import android.os.Build
import android.view.WindowManager
import androidx.annotation.RequiresApi
import androidx.core.graphics.scale
import io.jeph.apollo.overlay.SAFE_AREA
import java.io.ByteArrayOutputStream

private const val MAX_EDGE = 1568
private const val MAX_BYTES = 1024 * 1024
private const val RGB = 0xffffff

// Android outlines the screen while an assistant reads it.
private const val OUTLINE_DP = 8
private val QUALITIES = listOf(90, 75, 60, 45, 30, 15)

internal data class PictureSize(val width: Int, val height: Int)

internal data class PictureArea(val left: Int, val top: Int, val right: Int, val bottom: Int)

internal fun fittedSize(width: Int, height: Int): PictureSize {
    val longest = maxOf(width, height)
    if (longest <= MAX_EDGE) return PictureSize(width, height)
    return PictureSize(
        (width * MAX_EDGE / longest).coerceAtLeast(1),
        (height * MAX_EDGE / longest).coerceAtLeast(1)
    )
}

internal fun isBlack(area: PictureArea, readRow: (y: Int, row: IntArray) -> Unit): Boolean {
    if (area.left >= area.right || area.top >= area.bottom) return false
    val row = IntArray(area.right - area.left)
    return (area.top until area.bottom).all { y ->
        readRow(y, row)
        row.all { it and RGB == 0 }
    }
}

internal fun fittingJpeg(compress: (quality: Int) -> ByteArray?): ByteArray? =
    QUALITIES.asSequence().mapNotNull(compress).firstOrNull { it.size <= MAX_BYTES }

/** What Android itself draws at the edges of the screen, even over an app that hides its own. */
@RequiresApi(Build.VERSION_CODES.S)
internal fun WindowManager.systemEdges(resources: Resources): Insets {
    val bars = maximumWindowMetrics.windowInsets.getInsetsIgnoringVisibility(SAFE_AREA)
    val outline = (OUTLINE_DP * resources.displayMetrics.density).toInt()
    return Insets.add(bars, Insets.of(outline, outline, outline, outline))
}

@RequiresApi(Build.VERSION_CODES.S)
internal fun Bitmap.toCapturedImage(system: Insets): CapturedImage {
    val ratio = fittedSize(width, height).width.toFloat() / width
    val picture = toPicture() ?: return CaptureFailure.FAILED
    return try {
        if (picture.isBlackWithin(system, ratio)) {
            CaptureFailure.BLOCKED
        } else {
            fittingJpeg(picture::jpeg)?.let(::Jpeg) ?: CaptureFailure.FAILED
        }
    } finally {
        picture.recycle()
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private fun Bitmap.isBlackWithin(system: Insets, ratio: Float): Boolean {
    // Scaling blends what Android draws into the row or column beside them.
    val content = PictureArea(
        left = (system.left * ratio).toInt() + 1,
        top = (system.top * ratio).toInt() + 1,
        right = width - (system.right * ratio).toInt() - 1,
        bottom = height - (system.bottom * ratio).toInt() - 1
    )
    return isBlack(content) { y, row ->
        getPixels(row, 0, row.size, content.left, y, row.size, 1)
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private fun Bitmap.toPicture(): Bitmap? {
    val readable = if (config == Bitmap.Config.HARDWARE) {
        copy(Bitmap.Config.ARGB_8888, false).also { recycle() } ?: return null
    } else {
        this
    }
    val size = fittedSize(readable.width, readable.height)
    val picture = readable.scale(size.width, size.height)
    if (picture !== readable) readable.recycle()
    return picture
}

private fun Bitmap.jpeg(quality: Int): ByteArray? {
    val output = ByteArrayOutputStream()
    return if (compress(Bitmap.CompressFormat.JPEG, quality, output)) output.toByteArray() else null
}
