package io.jeph.apollo.assistant

/** In pixels. */
const val MAX_EDGE = 1568

data class PictureSize(val width: Int, val height: Int)

fun fittedSize(width: Int, height: Int): PictureSize {
    val longest = maxOf(width, height)
    if (longest <= MAX_EDGE) return PictureSize(width, height)
    return PictureSize(width * MAX_EDGE / longest, height * MAX_EDGE / longest)
}
