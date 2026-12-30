package io.jeph.apollo.control

private const val NO_WINDOW = "There is nothing to pinch on this screen."
private const val COVERED = "Something covers this element."
private const val NO_ROOM =
    "There is no room for two fingers there. Choose a place further from the edges or a larger element."

/** An element this large is what the pinch is meant for, such as a map in half of the window. */
private const val LARGE_PART = 4

internal class PinchPlan(val middle: ScreenPoint, val fingers: List<List<ScreenPoint>>)

/** Pinches [element] or around [point], or else in the middle of the window in use. */
internal fun Sight.pinching(
    action: AndroidAction.Pinch,
    element: ListedElement?,
    point: ScreenPoint?
): PinchPlan {
    val window = when {
        element != null -> screen.windowOf(element)
        point != null -> screen.windowAt(point.x, point.y)
        else -> screen.front
    } ?: refuse(AndroidControlError.NOT_FOUND, NO_WINDOW)
    val room = screen.aboveKeyboard(window.bounds.within(display), window)
    val target = element?.let(screen::visibleAreaOf) ?: room
    val middle = point ?: target.middle
    if (screen.windowAt(middle.x, middle.y) !== window) {
        refuse(AndroidControlError.FAILED, COVERED)
    }
    val under = element ?: screen.elementAt(middle.x, middle.y)
    val around = under
        ?.let { screen.visibleAreaOf(it) }
        ?.takeIf { element != null || it.size * LARGE_PART >= room.size }
    val fingers = PinchPath(display, middle)
        .fingers(action.scale, action.rotation, startIn = around ?: room, room = room) {
            screen.footing(it, window, under)
        }
    return PinchPlan(middle, fingers ?: refuse(AndroidControlError.FAILED, NO_ROOM))
}

private fun Screen.footing(
    at: ScreenPoint,
    window: ListedWindow,
    pinched: ListedElement?
): Footing {
    val touched = elementAt(at.x, at.y)
    return when {
        windowAt(at.x, at.y) !== window -> Footing.BLOCKED
        touched == null || touched === pinched -> Footing.FREE
        touched.element.role.isStructure -> Footing.FREE
        else -> Footing.CONTROL
    }
}
