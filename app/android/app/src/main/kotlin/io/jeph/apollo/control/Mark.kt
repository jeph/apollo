package io.jeph.apollo.control

/** What the user sees of an action on the screen. */
internal sealed interface Mark {
    /**
     * Around an element. A [touch] in the middle of it is only there if a finger touches it. If it
     * [opensKeyboard], the mark goes at once, or it would lie on top of the keyboard.
     */
    data class Outline(
        val element: ListedElement,
        val area: ScreenArea,
        val touch: TouchManner? = null,
        val action: String? = null,
        val opensKeyboard: Boolean = false
    ) : Mark

    data class Spot(val at: ScreenPoint, val touch: TouchManner) : Mark

    /** Of one or more fingers, after a moment in which they stay if this [isHeld]. */
    data class Way(
        val fingers: List<List<ScreenPoint>>,
        val moveMs: Long,
        val isHeld: Boolean = false
    ) : Mark

    /** Points in the [direction] in which more content of the [area] comes up. */
    data class Sign(val direction: ScrollDirection, val area: ScreenArea) : Mark

    /** Whether both are for the same target, wherever it is by now. */
    fun isSameTargetAs(other: Mark): Boolean = when (this) {
        is Outline -> other is Outline && element.number == other.element.number
        is Spot -> other is Spot
        is Way -> other is Way
        is Sign -> other is Sign
    }
}

/** Returns null if the whole screen changes or if there is nothing to be seen of the target. */
internal fun Plan.mark(now: Sight): Mark? = when (action) {
    is AndroidAction.OpenApp, is AndroidAction.OpenLink -> null

    is AndroidAction.Scroll -> Mark.Sign(action.direction, scrolledArea(now))

    is AndroidAction.Swipe -> (deed as? Deed.Touch)?.way

    is AndroidAction.Pinch -> (deed as? Deed.Pinch)?.let {
        Mark.Way(it.fingers, GestureTiming.PINCH_MS)
    }

    is AndroidAction.Tap -> tapMark(action, now)

    is AndroidAction.Perform -> outline(now)?.copy(action = plainLabel(action.name))

    is AndroidAction.TypeText -> outline(now)?.beforeKeyboard(now)

    is AndroidAction.PressKey -> outline(now)
}

private val Deed.Touch.way
    get() = when (manner) {
        TouchManner.DRAG ->
            Mark.Way(listOf(listOf(from, to)), GestureTiming.DRAG_MS, isHeld = true)

        else -> Mark.Way(listOf(listOf(from, to)), GestureTiming.SWIPE_MS)
    }

private fun Plan.scrolledArea(now: Sight): ScreenArea {
    val screen = now.screen
    val area = scrolled?.let(screen::visibleAreaOf)
        ?: screen.front?.let { screen.aboveKeyboard(it.bounds, it) }
        ?: now.display
    return area.within(now.display)
}

/** An outline of most of the screen wouldn't show where the finger goes. */
private fun Plan.tapMark(tap: AndroidAction.Tap, now: Sight): Mark? {
    val touch = deed as? Deed.Touch
    val outline = outline(now)?.copy(touch = touch?.manner)?.beforeKeyboard(now)
    val isPlace = tap.target is TapTarget.Point || (outline?.area?.fills(now.display) ?: true)
    return if (touch != null && isPlace) Mark.Spot(touch.from, touch.manner) else outline
}

private fun Plan.outline(now: Sight): Mark.Outline? {
    val element = element ?: return null
    val area = now.screen.visibleAreaOf(element)
    return if (area.isEmpty) null else Mark.Outline(element, area)
}

private fun Mark.Outline.beforeKeyboard(now: Sight) =
    copy(opensKeyboard = element.element.isEditable && now.screen.keyboard == null)

internal fun ScreenArea.fills(display: ScreenArea) = size * 2 > display.size
