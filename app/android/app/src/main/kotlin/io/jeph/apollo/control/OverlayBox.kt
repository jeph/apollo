package io.jeph.apollo.control

import kotlin.math.abs

internal data class OverlayBox(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width get() = right - left
    val height get() = bottom - top

    fun grownBy(margin: Int) =
        OverlayBox(left - margin, top - margin, right + margin, bottom + margin)

    fun movedTo(top: Int) = copy(top = top, bottom = top + height)

    fun overlap(other: OverlayBox): Long {
        val shared = minOf(right, other.right) - maxOf(left, other.left)
        val sharedHeight = minOf(bottom, other.bottom) - maxOf(top, other.top)
        return shared.coerceAtLeast(0).toLong() * sharedHeight.coerceAtLeast(0)
    }
}

/** Keeps [wanted] where it is if that is clear, or else tries the ends of the [area] first. */
internal fun placeOverlay(
    wanted: OverlayBox,
    area: OverlayBox,
    avoided: List<OverlayBox>
): OverlayBox {
    val lowest = (area.bottom - wanted.height).coerceAtLeast(area.top)
    val nextToAvoided = avoided
        .flatMap { listOf(it.top - wanted.height, it.bottom) }
        .sortedBy { abs(it - wanted.top) }
    return (listOf(wanted.top, area.top, lowest) + nextToAvoided)
        .map { wanted.movedTo(it.coerceIn(area.top, lowest)) }
        .minBy { place -> avoided.sumOf(place::overlap) }
}
