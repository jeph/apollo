package io.jeph.apollo.control

internal fun ControlRequest.sensitiveQuestion(): Question? {
    val name = element?.run { sensitiveWording() ?: wording().firstOrNull() }
    return when (action) {
        is PhoneAction.Tap -> tapQuestion(name, action.gesture)
            .takeIf { element.isSensitiveToTouch() }

        is PhoneAction.Swipe -> swipeQuestion(name)

        is PhoneAction.Scroll -> swipeQuestion(name).takeIf { isSwipedScroll }

        is PhoneAction.Perform -> Question.PerformAction(appLabel, name, action.name)
            .takeIf { isSensitiveActionName(action.name) || element.isSensitive() }

        is PhoneAction.TypeText -> Question.SubmitText(appLabel, submittedText())
            .takeIf { action.submit && element.takesMessages() }

        is PhoneAction.PressKey -> enterQuestion(name)
            .takeIf { action.key == PhoneKey.ENTER && element.isSensitive() }

        is PhoneAction.OpenApp, is PhoneAction.OpenLink -> null
    }
}

internal fun ControlRequest.sensitiveSubject(): SensitiveSubject {
    val actionName = (action as? PhoneAction.Perform)?.name?.takeIf(::isSensitiveActionName)
    val wording = listOfNotNull(actionName) + element?.wording().orEmpty()
    return SensitiveSubject(app?.packageName, normalised(wording.joinToString(" ")))
}

private val ControlRequest.appLabel get() = app?.label.orEmpty()

private fun ControlRequest.tapQuestion(name: String?, gesture: TapGesture) = when (gesture) {
    TapGesture.TAP -> Question.TapElement(appLabel, name.orEmpty())
    TapGesture.DOUBLE_TAP -> Question.PerformAction(appLabel, name, "Double-tap")
    TapGesture.LONG_PRESS -> Question.PerformAction(appLabel, name, "Press and hold")
}

private fun ControlRequest.swipeQuestion(name: String?): Question? =
    Question.PerformAction(appLabel, name, "Swipe").takeIf { element.isSensitiveToTouch() }

private fun ControlRequest.enterQuestion(name: String?): Question =
    if (element?.isEditable == true) {
        Question.SubmitText(appLabel, submittedText())
    } else {
        Question.PerformAction(appLabel, name, "Enter")
    }

private fun ControlRequest.submittedText(): SubmittedText {
    val value = element?.takeUnless { it.isPasswordField() }?.valueAfterTyping
    return when {
        value != null -> SubmittedText.Whole(value)
        action !is PhoneAction.TypeText -> SubmittedText.Unknown
        action.replace -> SubmittedText.Whole(action.text)
        else -> SubmittedText.Added(action.text)
    }
}
