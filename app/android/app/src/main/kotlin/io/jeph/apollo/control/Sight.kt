package io.jeph.apollo.control

private const val GONE = "This element is gone or has changed. Use the new list."
private const val OTHER_SCREEN =
    "The screen has changed since the last picture. Look at it again for a new one."
private const val ON_KEYBOARD = "The keyboard is there. Use mobile_type to enter text."
private const val ON_APOLLO = "Apollo's bubble is there."
private const val COVERED = "Something covers this element."
private const val FILLED = "Other elements fill this one. Use one of those instead."
private val TOUCH_SPOTS = listOf(1 to 2, 1 to 4, 3 to 4)

/** The screen at one moment. */
internal class Sight(val screen: Screen, val display: ScreenArea) {
    /** Whether the user has touched the screen since, so that places on it may have moved. */
    var isOutdated = false

    /** The element that Hermes means by [number], if it still is what Hermes saw. */
    fun element(number: Int, seen: Sight?): ListedElement {
        val hasSeen = seen != null && number in seen.screen.listed
        return screen.listed[number].takeIf { hasSeen } ?: refuse(AndroidControlError.STALE, GONE)
    }

    /** The place that Hermes means by [point], if it still shows the app that Hermes saw. */
    fun touchedAt(point: PicturePoint, pictured: Sight?): ScreenPoint {
        val place = place(point)
        when (screen.windowKindAt(place.x, place.y)) {
            WindowKind.KEYBOARD -> refuse(AndroidControlError.FAILED, ON_KEYBOARD)
            WindowKind.APOLLO -> refuse(AndroidControlError.FAILED, ON_APOLLO)
            else -> Unit
        }
        val isSame = pictured != null && !pictured.isOutdated && pictured.display == display &&
            pictured.screen.packageAt(place.x, place.y) == screen.packageAt(place.x, place.y)
        if (!isSame) refuse(AndroidControlError.STALE, OTHER_SCREEN)
        return place
    }

    fun place(point: PicturePoint): ScreenPoint = display.pointAt(point)
        ?: refuse(
            AndroidControlError.FAILED,
            "x and y have to be inside the picture of the screen."
        )

    /**
     * Where a finger touches [target] and nothing else. A list has no such place of its own, so
     * touching one means touching whatever is in the middle of it.
     */
    fun touchableSpot(target: ListedElement): ScreenPoint {
        val window = screen.windowOf(target)
        val uncovered = target.element.area.spots()
            .filter { screen.windowAt(it.x, it.y) === window }
        if (uncovered.isEmpty()) refuse(AndroidControlError.FAILED, COVERED)
        if (target.element.role.isStructure) return uncovered.first()
        return uncovered.find { screen.elementAt(it.x, it.y) === target }
            ?: refuse(AndroidControlError.FAILED, FILLED)
    }
}

private fun ScreenArea.spots(): List<ScreenPoint> = TOUCH_SPOTS.flatMap { (down, downOf) ->
    TOUCH_SPOTS.map { (across, acrossOf) ->
        ScreenPoint(left + width * across / acrossOf, top + height * down / downOf)
    }
}
