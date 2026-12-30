package io.jeph.apollo.control

internal const val AT_THE_END = "There is nothing more to scroll to in this direction."
private const val NO_WINDOW = "There is nothing to scroll on this screen."
private const val SWIPE_FROM = 0.75f
private const val SWIPE_TO = 0.25f
private val CROSSWISE = listOf(0.5f, 0.3f, 0.7f)

internal class ScrollPlan(val deed: Deed, val area: ListedElement?)

/** Scrolls the area around [element], or else the largest one in the window in use. */
internal fun Sight.scrolling(direction: ScrollDirection, element: ListedElement?): ScrollPlan {
    val areas = if (element == null) mainAreas() else areasAround(element)
    val scrolling = areas.find { it.scrolls(direction) || it.scrolls(direction.opposite) }
    val action = scrolling?.element?.node?.scrolls?.get(direction)
    if (scrolling != null) {
        if (action == null) refuse(AndroidControlError.FAILED, AT_THE_END)
        return ScrollPlan(Deed.Act(scrolling.element, action), scrolling)
    }
    val area = areas.firstOrNull() ?: element
    val window = (if (area == null) screen.front else screen.windowOf(area))
        ?: refuse(AndroidControlError.NOT_FOUND, NO_WINDOW)
    val bounds = area?.element?.area ?: window.bounds
    return ScrollPlan(window.swipeWithin(bounds, direction, now = this), area)
}

/** Whether nothing inside [area] has moved. Without anything to compare, it may have. */
internal fun Screen.standsStillSince(before: Screen, area: ScreenArea): Boolean {
    val places = placesIn(area)
    return places.isNotEmpty() && places == before.placesIn(area)
}

private fun Screen.placesIn(area: ScreenArea): Map<Int, ScreenArea> = listed
    .filterValues { !it.element.role.isStructure && !it.element.area.within(area).isEmpty }
    .mapValues { it.value.element.area }

private fun Sight.mainAreas(): List<ListedElement> = screen.front?.elements.orEmpty()
    .filter { it.element.node.isScrollable }
    .sortedByDescending { it.element.area.size }

private fun Sight.areasAround(element: ListedElement): List<ListedElement> {
    val inside = screen.windowOf(element)?.elements.orEmpty()
    var depth = element.depth + 1
    return inside.take(inside.indexOfFirst { it === element } + 1).asReversed()
        .filter { above -> (above.depth < depth).also { if (it) depth = above.depth } }
        .filter { it.element.node.isScrollable }
}

private fun ListedElement.scrolls(direction: ScrollDirection) = direction in element.node.scrolls

private fun ListedWindow.swipeWithin(
    bounds: ScreenArea,
    direction: ScrollDirection,
    now: Sight
): Deed.Touch {
    val screen = now.screen
    val display = now.display
    val keyboard = screen.keyboard
    val area = bounds.within(display.copy(bottom = keyboard?.bounds?.top ?: display.bottom))
    return CROSSWISE.map { area.swipe(direction, it) }
        .find { screen.windowAt(it.from.x, it.from.y) === this }
        ?: refuse(AndroidControlError.FAILED, "Something covers the area to scroll.")
}

private fun ScreenArea.swipe(direction: ScrollDirection, crosswise: Float): Deed.Touch {
    fun at(along: Float) = when (direction) {
        ScrollDirection.UP, ScrollDirection.DOWN -> point(crosswise, along)
        ScrollDirection.LEFT, ScrollDirection.RIGHT -> point(along, crosswise)
    }

    val start = at(SWIPE_FROM)
    val end = at(SWIPE_TO)
    return when (direction) {
        ScrollDirection.DOWN, ScrollDirection.RIGHT ->
            Deed.Touch(start, end, TouchManner.SWIPE)

        ScrollDirection.UP, ScrollDirection.LEFT -> Deed.Touch(end, start, TouchManner.SWIPE)
    }
}

private fun ScreenArea.point(across: Float, down: Float) =
    ScreenPoint(left + (width * across).toInt(), top + (height * down).toInt())

private val ScrollDirection.opposite
    get() = when (this) {
        ScrollDirection.UP -> ScrollDirection.DOWN
        ScrollDirection.DOWN -> ScrollDirection.UP
        ScrollDirection.LEFT -> ScrollDirection.RIGHT
        ScrollDirection.RIGHT -> ScrollDirection.LEFT
    }
