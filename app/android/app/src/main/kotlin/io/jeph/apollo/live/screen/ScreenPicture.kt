package io.jeph.apollo.live.screen

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.core.graphics.createBitmap
import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.PictureSize
import io.jeph.apollo.assistant.isBlack
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

internal fun sharedPictureSize(width: Int, height: Int): PictureSize {
    val ratio = minOf(
        1f,
        ScreenRules.PICTURE_SHORT_SIDE.toFloat() / minOf(width, height),
        ScreenRules.PICTURE_LONG_SIDE.toFloat() / maxOf(width, height)
    )
    return PictureSize((width * ratio).toInt(), (height * ratio).toInt())
}

/** A frame that no longer needs the capture. */
internal class ScreenPicture(
    pixels: ByteBuffer,
    stride: Int,
    private val size: PictureSize,
    private val covers: List<PictureArea>,
    private val content: PictureArea
) {
    private val bitmap = createBitmap(stride, size.height).apply {
        copyPixelsFromBuffer(pixels.duplicate())
    }

    /** Can take a while. */
    fun look(): ScreenLook? {
        val look = if (isBlocked()) {
            ScreenLook.Unseen(ScreenObstacle.BLOCKED)
        } else {
            // Whoever reads the picture has to notice that text ends here.
            paintCovers(ScreenRules.COVER_COLOR)
            jpeg()?.let(ScreenLook::Picture)
        }
        bitmap.recycle()
        return look
    }

    private fun isBlocked(): Boolean {
        paintCovers(Color.BLACK)
        return isBlack(content) { y, row ->
            bitmap.getPixels(row, 0, row.size, content.left, y, row.size, 1)
        }
    }

    private fun paintCovers(color: Int) {
        val canvas = Canvas(bitmap)
        val paint = Paint().also { it.color = color }
        for (cover in covers) {
            canvas.drawRect(
                cover.left.toFloat(),
                cover.top.toFloat(),
                cover.right.toFloat(),
                cover.bottom.toFloat(),
                paint
            )
        }
    }

    private fun jpeg(): ByteArray? {
        val whole = Bitmap.createBitmap(bitmap, 0, 0, size.width, size.height)
        val output = ByteArrayOutputStream()
        val quality = ScreenRules.JPEG_QUALITY
        val isWritten = whole.compress(Bitmap.CompressFormat.JPEG, quality, output)
        if (whole !== bitmap) whole.recycle()
        return if (isWritten) output.toByteArray() else null
    }
}
