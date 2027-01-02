package io.jeph.apollo.control

data class PicturePoint(val x: Int, val y: Int)

data class ScreenPoint(val x: Int, val y: Int)

data class ScreenArea(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width get() = (right - left).coerceAtLeast(0)
    val height get() = (bottom - top).coerceAtLeast(0)
    val size get() = width.toLong() * height
    val isEmpty get() = size == 0L

    val middle get() = ScreenPoint((left + right) / 2, (top + bottom) / 2)

    fun contains(x: Int, y: Int) = x in left until right && y in top until bottom

    fun within(other: ScreenArea) = ScreenArea(
        maxOf(left, other.left),
        maxOf(top, other.top),
        minOf(right, other.right),
        minOf(bottom, other.bottom)
    )
}

/** Leaves out the end of this area where [bar] is. */
fun ScreenArea.besides(bar: ScreenArea?): ScreenArea = when {
    bar == null || bar.within(this).isEmpty -> this
    bar.top + bar.bottom < top + bottom -> copy(top = bar.bottom)
    else -> copy(bottom = bar.top)
}
