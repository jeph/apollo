package io.jeph.apollo.control

private const val MAX_TARGET_LENGTH = 200

/** What an action comes down to on the screen of the moment. */
internal data class Plan(
    val action: AndroidAction,
    val deed: Deed,
    val app: ControlledApp?,
    val element: ListedElement? = null,
    val isInShade: Boolean = false,
    val scrolled: ListedElement? = null
) {
    /** The name of what this is done to, which is for Hermes and the user. */
    val target: String?
        get() = cleaned(
            when {
                deed is Deed.Launch -> deed.link?.host ?: deed.app?.app?.label
                action is AndroidAction.Scroll -> scrolled?.element?.label
                else -> element?.element?.run { label ?: hint }
            },
            MAX_TARGET_LENGTH
        )

    /** Android then asks the user which app opens the link. */
    val letsUserPickApp get() = deed is Deed.Launch && deed.app == null

    fun hasTargetOf(other: Plan): Boolean =
        app == other.app && element?.number == other.element?.number

    fun step(): String {
        val name = target?.let { " “$it”" }
        return when (action) {
            is AndroidAction.OpenApp, is AndroidAction.OpenLink -> "Opening ${target.orEmpty()}"
            is AndroidAction.Tap -> action.gesture.doing + (name ?: " the screen")
            is AndroidAction.TypeText -> "Typing" + name?.let { " in$it" }.orEmpty()
            is AndroidAction.Scroll -> "Scrolling ${action.direction.name.lowercase()}"
            is AndroidAction.Swipe -> if (action.hold) "Dragging" else "Swiping"
            is AndroidAction.Pinch -> action.pinching
            is AndroidAction.PressKey -> action.key.pressing
            is AndroidAction.Perform -> "Using “${action.name}”"
        }
    }
}

private val TapGesture.doing
    get() = when (this) {
        TapGesture.TAP -> "Tapping"
        TapGesture.DOUBLE_TAP -> "Double-tapping"
        TapGesture.LONG_PRESS -> "Holding"
    }

private val AndroidAction.Pinch.pinching: String
    get() {
        val zooming = when {
            scale > 1f -> "Zooming in"
            scale < 1f -> "Zooming out"
            else -> return "Rotating"
        }
        return if (rotation == 0) zooming else "$zooming and rotating"
    }

private val AndroidKey.pressing
    get() = when (this) {
        AndroidKey.BACK -> "Going back"
        AndroidKey.HOME -> "Going to the home screen"
        AndroidKey.RECENTS -> "Opening recent apps"
        AndroidKey.ENTER -> "Pressing Enter"
        AndroidKey.NOTIFICATIONS -> "Opening notifications"
        AndroidKey.QUICK_SETTINGS -> "Opening quick settings"
    }
