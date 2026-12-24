package io.jeph.apollo.control

import io.jeph.apollo.assistant.fittedSize

/** Where on this display [point] of its picture is, or null if the picture has no such point. */
internal fun ScreenArea.pointAt(point: PicturePoint): ScreenPoint? {
    val picture = fittedSize(width, height)
    if (point.x !in 0 until picture.width || point.y !in 0 until picture.height) return null
    return ScreenPoint(
        middleOfPixel(point.x, picture.width, width),
        middleOfPixel(point.y, picture.height, height)
    )
}

private fun middleOfPixel(pixel: Int, pictureEdge: Int, displayEdge: Int): Int =
    ((2L * pixel + 1) * displayEdge / (2L * pictureEdge)).toInt()
