package io.jeph.apollo.control

private const val MAX_TARGET_LENGTH = 200

/** What an action comes down to on the screen of the moment. */
internal data class Plan(
    val action: PhoneAction,
    val deed: Deed,
    val app: ControlledApp?,
    val element: ListedElement? = null,
    val onHomeOrSystemBar: Boolean = false,
    val scrolled: ListedElement? = null
) {
    /** The name of what this is done to, which is for Hermes and the user. */
    val target: String?
        get() = cleaned(
            when {
                deed is Deed.Launch -> deed.link?.host ?: deed.app?.app?.label
                action is PhoneAction.Scroll -> scrolled?.element?.label
                else -> element?.element?.run { label ?: hint }
            },
            MAX_TARGET_LENGTH
        )

    fun hasTargetOf(other: Plan): Boolean =
        app == other.app && element?.number == other.element?.number

    fun facts(): ElementFacts? = element?.element?.run {
        ElementFacts(
            label = label,
            hint = hint,
            role = role.word,
            isPassword = isPassword,
            isEditable = isEditable,
            action = node.clickLabel,
            valueAfterTyping = when (deed) {
                is Deed.Type -> deed.result.text
                is Deed.Submit -> node.fieldContent.text
                else -> null
            }
        )
    }

    fun step(): String {
        val name = target?.let { " “$it”" }
        return when (action) {
            is PhoneAction.OpenApp, is PhoneAction.OpenLink -> "Opening ${target.orEmpty()}"
            is PhoneAction.Tap -> action.gesture.doing + (name ?: " the screen")
            is PhoneAction.TypeText -> "Typing" + name?.let { " in$it" }.orEmpty()
            is PhoneAction.Scroll -> "Scrolling ${action.direction.name.lowercase()}"
            is PhoneAction.Swipe -> if (action.hold) "Dragging" else "Swiping"
            is PhoneAction.PressKey -> action.key.pressing
            is PhoneAction.Perform -> "Using “${action.name}”"
        }
    }
}

private val TapGesture.doing
    get() = when (this) {
        TapGesture.TAP -> "Tapping"
        TapGesture.DOUBLE_TAP -> "Double-tapping"
        TapGesture.LONG_PRESS -> "Holding"
    }

private val PhoneKey.pressing
    get() = when (this) {
        PhoneKey.BACK -> "Going back"
        PhoneKey.HOME -> "Going to the home screen"
        PhoneKey.RECENTS -> "Opening recent apps"
        PhoneKey.ENTER -> "Pressing Enter"
        PhoneKey.NOTIFICATIONS -> "Opening notifications"
        PhoneKey.QUICK_SETTINGS -> "Opening quick settings"
    }
