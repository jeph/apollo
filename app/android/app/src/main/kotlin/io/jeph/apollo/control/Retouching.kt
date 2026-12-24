package io.jeph.apollo.control

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import androidx.core.graphics.withClip
import kotlin.math.abs

/** Returns a copy, or null if there is no memory for it. */
internal fun Bitmap.retouched(patches: List<Patch<Bitmap>>): Bitmap? {
    val picture = copy(Bitmap.Config.ARGB_8888, true) ?: return null
    val canvas = Canvas(picture)
    val areas = patches.associateWith { it.area.within(picture.area).toRect() }
        .filterValues { !it.isEmpty }
    // What stands beside one part of Apollo may be another part of it.
    val black = Paint().apply { color = Color.BLACK }
    areas.values.forEach { canvas.drawRect(it, black) }
    val blending = Paint(Paint.FILTER_BITMAP_FLAG)
    areas.values.forEach { area ->
        picture.surroundings(area)?.let { surroundings ->
            try {
                canvas.drawBitmap(surroundings, null, area, blending)
            } finally {
                surroundings.recycle()
            }
        }
    }
    canvas.drawLayers(areas)
    return picture
}

private fun Canvas.drawLayers(areas: Map<Patch<Bitmap>, Rect>) {
    val readable = mutableMapOf<Bitmap, Bitmap>()
    try {
        for (frame in areas.keys.flatMap { it.layers }.map { it.frame }.distinct()) {
            frame.copy(Bitmap.Config.ARGB_8888, false)?.let { readable[frame] = it }
        }
        areas.forEach { (patch, area) ->
            withClip(area) {
                patch.layers.forEach { layer ->
                    readable[layer.frame]?.let { drawCentred(it, layer.area) }
                }
            }
        }
    } finally {
        readable.values.forEach(Bitmap::recycle)
    }
}

/** A picture of a window also has the margin for its shadow, which is the same on all sides. */
private fun Canvas.drawCentred(window: Bitmap, area: ScreenArea) = drawBitmap(
    window,
    area.left - (window.width - area.width) / 2f,
    area.top - (window.height - area.height) / 2f,
    null
)

/**
 * Stands in for a background that belongs to no window, such as the wallpaper. Has the pixels of
 * two opposite sides of [area], which blend into each other when this is stretched over it.
 */
private fun Bitmap.surroundings(area: Rect): Bitmap? {
    val rows = listOfNotNull(
        area.top.takeIf { it > 0 }?.let { row(it - 1, area) },
        area.bottom.takeIf { it < height }?.let { row(it, area) }
    )
    val columns = listOfNotNull(
        area.left.takeIf { it > 0 }?.let { column(it - 1, area) },
        area.right.takeIf { it < width }?.let { column(it, area) }
    )
    // An icon at the edge would be smeared over the area.
    val calmest = listOf(rows, columns).filter { it.isNotEmpty() }
        .minByOrNull { pair -> pair.maxOf { it.roughness() } } ?: return null
    val isRows = calmest === rows
    val pixels = IntArray(calmest.size * calmest.first().size) { index ->
        if (isRows) {
            calmest[index / area.width()][index % area.width()]
        } else {
            calmest[index % calmest.size][index / calmest.size]
        }
    }
    val stretchedWidth = if (isRows) area.width() else calmest.size
    return Bitmap.createBitmap(
        pixels,
        stretchedWidth,
        pixels.size / stretchedWidth,
        Bitmap.Config.ARGB_8888
    )
}

private fun Bitmap.row(y: Int, area: Rect) = IntArray(area.width())
    .also { getPixels(it, 0, it.size, area.left, y, it.size, 1) }

private fun Bitmap.column(x: Int, area: Rect) = IntArray(area.height())
    .also { getPixels(it, 0, 1, x, area.top, 1, it.size) }

/** How much neighbouring pixels differ on average. */
private fun IntArray.roughness(): Double = asSequence()
    .zipWithNext { one, next -> abs(Color.green(one) - Color.green(next)) }
    .average()

private val Bitmap.area get() = ScreenArea(0, 0, width, height)

private fun ScreenArea.toRect() = Rect(left, top, left + width, top + height)
