package io.jeph.apollo.overlay

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.util.LruCache
import androidx.core.graphics.createBitmap
import kotlin.math.ceil

private const val SAMPLE_TEXT_SIZE = 128
private const val SAMPLE_MARGIN = SAMPLE_TEXT_SIZE / 2
private const val SAMPLE_HEIGHT = SAMPLE_TEXT_SIZE + 2 * SAMPLE_MARGIN
private const val SAMPLE_BASELINE = SAMPLE_TEXT_SIZE + SAMPLE_MARGIN
private const val CACHED_GLYPHS = 16

internal data class GlyphCenter(val x: Float, val y: Float)

internal class GlyphPainter(private val textSize: Float) {
    private val paint = glyphPaint(textSize)
    private val centers = object : LruCache<String, GlyphCenter>(CACHED_GLYPHS) {
        override fun create(glyph: String) = measureCenter(glyph)
    }

    fun draw(canvas: Canvas, glyph: String, color: Int, x: Float, y: Float) {
        if (glyph.isEmpty()) return
        val center = centers.get(glyph)
        paint.color = color
        canvas.drawText(glyph, x - center.x * textSize, y - center.y * textSize, paint)
    }
}

private fun glyphPaint(size: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = size }

// Paint.getTextBounds includes the transparent margins of emoji images, so measure drawn pixels.
private fun measureCenter(glyph: String): GlyphCenter {
    val paint = glyphPaint(SAMPLE_TEXT_SIZE.toFloat())
    val width = ceil(paint.measureText(glyph)).toInt() + 2 * SAMPLE_MARGIN
    val bitmap = createBitmap(width, SAMPLE_HEIGHT)
    Canvas(bitmap)
        .drawText(glyph, SAMPLE_MARGIN.toFloat(), SAMPLE_BASELINE.toFloat(), paint)
    val pixels = IntArray(width * SAMPLE_HEIGHT)
    bitmap.getPixels(pixels, 0, width, 0, 0, width, SAMPLE_HEIGHT)
    bitmap.recycle()
    val center = visibleCenter(pixels, width)
    return GlyphCenter(
        (center.x - SAMPLE_MARGIN) / SAMPLE_TEXT_SIZE,
        (center.y - SAMPLE_BASELINE) / SAMPLE_TEXT_SIZE
    )
}

internal fun visibleCenter(pixels: IntArray, width: Int): GlyphCenter {
    var left = width
    var right = 0
    var top = pixels.size / width
    var bottom = 0
    for (index in pixels.indices) {
        if (pixels[index] == Color.TRANSPARENT) continue
        val x = index % width
        val y = index / width
        left = minOf(left, x)
        right = maxOf(right, x + 1)
        top = minOf(top, y)
        bottom = maxOf(bottom, y + 1)
    }
    return GlyphCenter((left + right) / 2f, (top + bottom) / 2f)
}
