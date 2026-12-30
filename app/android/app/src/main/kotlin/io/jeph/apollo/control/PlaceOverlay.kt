package io.jeph.apollo.control

import kotlin.math.abs

/**
 * Keeps [wanted] where it is if that is clear, or else tries the ends of the [area] first. Covers
 * what is [spared] rather than what is [avoided].
 */
internal fun placeOverlay(
    wanted: ScreenArea,
    area: ScreenArea,
    avoided: List<ScreenArea>,
    spared: List<ScreenArea> = emptyList()
): ScreenArea {
    val lowest = area.bottom - wanted.height
    val nextToAvoided = (avoided + spared)
        .flatMap { listOf(it.top - wanted.height, it.bottom) }
        .sortedBy { abs(it - wanted.top) }
    return (listOf(wanted.top, area.top, lowest) + nextToAvoided)
        .map { it.coerceIn(area.top, lowest) }
        .map { top -> wanted.copy(top = top, bottom = top + wanted.height) }
        .minWith(compareBy({ it.coveredOf(avoided) }, { it.coveredOf(spared) }))
}

private fun ScreenArea.coveredOf(areas: List<ScreenArea>) = areas.sumOf { within(it).size }
