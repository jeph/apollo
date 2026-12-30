package io.jeph.apollo.control

/** Leaves out the end of this area where [bar] is. */
internal fun ScreenArea.besides(bar: ScreenArea?): ScreenArea = when {
    bar == null || bar.within(this).isEmpty -> this
    bar.top + bar.bottom < top + bottom -> copy(top = bar.bottom)
    else -> copy(bottom = bar.top)
}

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
