package io.jeph.apollo.control

/** The middle of a sign that points at an end of the [scrolled] area from within [clear]. */
internal fun signPlace(
    direction: ScrollDirection,
    scrolled: ScreenArea,
    clear: ScreenArea,
    fromEnd: Int
): ScreenPoint {
    val area = scrolled.within(clear).takeUnless { it.isEmpty } ?: clear
    val middle = area.middle
    return when (direction) {
        ScrollDirection.UP -> middle.copy(y = minOf(area.top + fromEnd, middle.y))
        ScrollDirection.DOWN -> middle.copy(y = maxOf(area.bottom - fromEnd, middle.y))
        ScrollDirection.LEFT -> middle.copy(x = minOf(area.left + fromEnd, middle.x))
        ScrollDirection.RIGHT -> middle.copy(x = maxOf(area.right - fromEnd, middle.x))
    }
}
