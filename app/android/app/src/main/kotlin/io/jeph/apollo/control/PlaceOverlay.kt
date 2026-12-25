package io.jeph.apollo.control

import kotlin.math.abs

/** Keeps [wanted] where it is if that is clear, or else tries the ends of the [area] first. */
internal fun placeOverlay(
    wanted: ScreenArea,
    area: ScreenArea,
    avoided: List<ScreenArea>
): ScreenArea {
    val lowest = area.bottom - wanted.height
    val nextToAvoided = avoided
        .flatMap { listOf(it.top - wanted.height, it.bottom) }
        .sortedBy { abs(it - wanted.top) }
    return (listOf(wanted.top, area.top, lowest) + nextToAvoided)
        .map { it.coerceIn(area.top, lowest) }
        .map { top -> wanted.copy(top = top, bottom = top + wanted.height) }
        .minBy { place -> avoided.sumOf { place.within(it).size } }
}
