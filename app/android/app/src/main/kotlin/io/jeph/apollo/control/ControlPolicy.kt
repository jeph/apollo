package io.jeph.apollo.control

private const val UNKNOWN_APP = "Apollo can't tell which app this is."
private const val APOLLO = "Apollo can't operate itself."
private const val PROTECTED =
    "Apollo never operates permission, installation or credential screens."
private const val PASSWORD = "Apollo never types into password fields."
private const val APOLLO_IN_SETTINGS = "Apollo never changes its own Android settings."
private const val SHADE =
    "Apollo never types in the notification shade. Open the app instead."

/** Why Apollo never does this, or null if it may be done. */
internal fun Plan.forbiddenBecause(now: Sight): String? = when {
    action.leavesApp || letsUserPickApp -> null
    app == null -> UNKNOWN_APP
    else -> app.forbiddenBecause(isInShade) ?: inputForbiddenBecause(app, now)
}

/** Whether this needs something on the screen, unlike going back or opening an app. */
internal val AndroidAction.worksOnScreen
    get() = when (this) {
        is AndroidAction.OpenApp, is AndroidAction.OpenLink -> false

        is AndroidAction.PressKey -> key == AndroidKey.ENTER

        is AndroidAction.Tap,
        is AndroidAction.TypeText,
        is AndroidAction.Scroll,
        is AndroidAction.Swipe,
        is AndroidAction.Pinch,
        is AndroidAction.Perform
        -> true
    }

private val AndroidAction.leavesApp
    get() = this is AndroidAction.PressKey && key != AndroidKey.BACK && key != AndroidKey.ENTER

private fun ControlledApp.forbiddenBecause(isInShade: Boolean): String? = when {
    isApollo -> APOLLO
    isProtected || (isSystemUi && !isInShade) -> PROTECTED
    else -> null
}

private fun Plan.inputForbiddenBecause(app: ControlledApp, now: Sight): String? {
    val isScrollAction = action is AndroidAction.Scroll && deed is Deed.Act
    val changesScreen = action.worksOnScreen && !isScrollAction
    return when {
        isInShade && mayWrite -> SHADE
        app.isSettings && changesScreen && now.namesApollo(this) -> APOLLO_IN_SETTINGS
        entersText && element?.element?.isPasswordField == true -> PASSWORD
        else -> null
    }
}

private val Plan.entersText
    get() = action is AndroidAction.TypeText || action is AndroidAction.Perform

private val Plan.mayWrite
    get() = deed is Deed.Type || deed is Deed.Submit ||
        (action is AndroidAction.Perform && element?.element?.isEditable == true)

private val ScreenElement.isPasswordField
    get() = isPassword ||
        (isEditable && listOfNotNull(label, hint).any(PASSWORD_WORDS::matches))

private fun Sight.namesApollo(plan: Plan): Boolean {
    val onScreen = screen.listed.values.flatMap { (_, element) ->
        listOfNotNull(element.label, element.value, element.hint) + element.actions.keys
    }
    return (onScreen + plan.element?.rowLabel.orEmpty()).any { "apollo" in normalised(it) }
}
