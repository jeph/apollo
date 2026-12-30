package io.jeph.apollo.control

/** Edges on the display in pixels. */
internal data class Box(val left: Float, val top: Float, val right: Float, val bottom: Float) {
    val width get() = right - left
    val height get() = bottom - top
    val size get() = width * height
    val middleX get() = (left + right) / 2
    val middleY get() = (top + bottom) / 2

    fun grown(by: Float) = Box(left - by, top - by, right + by, bottom + by)

    fun within(other: Box) = Box(
        maxOf(left, other.left),
        maxOf(top, other.top),
        minOf(right, other.right),
        minOf(bottom, other.bottom)
    )

    fun mixed(to: Box, share: Float) = Box(
        mix(left, to.left, share),
        mix(top, to.top, share),
        mix(right, to.right, share),
        mix(bottom, to.bottom, share)
    )
}

internal fun ScreenArea.toBox() =
    Box(left.toFloat(), top.toFloat(), right.toFloat(), bottom.toFloat())

/** Follows an area that moves in steps, without a jump. */
internal class GlidingArea(private var area: ScreenArea) {
    private var from = area.toBox()
    private var movedAt: Long? = null

    fun move(to: ScreenArea, now: Long) {
        if (to == area) return
        from = at(now)
        area = to
        movedAt = now
    }

    fun at(now: Long): Box {
        val movedAt = movedAt ?: return area.toBox()
        return from.mixed(area.toBox(), easeOut(share(now, movedAt, MarkTiming.GLIDE_MS)))
    }
}
