package io.jeph.apollo.control

private const val UNKNOWN_APP = "Apollo can't tell which app this is."
private const val UNKNOWN_FIELD = "Apollo can't tell which field this is."
private const val APOLLO = "Apollo can't operate itself."
private const val PROTECTED =
    "Apollo never operates permission, installation or credential screens."
private const val PASSWORD = "Apollo never types into password fields."
private const val APOLLO_IN_SETTINGS = "Apollo never changes its own Android settings."
private const val SHADE =
    "Apollo never types in the notification shade. Open the app instead."
internal const val UNSAFE_LINK =
    "Apollo only opens valid https, http, geo, tel, sms, smsto and mailto links, " +
        "without user info or dial codes."

internal data class ControlRequest(
    val task: String,
    val action: PhoneAction,
    val app: ControlledApp?,
    val element: ElementFacts?,
    val onHomeOrSystemBar: Boolean,
    val screenNamesApollo: Boolean,
    val confirmSensitive: Boolean,
    val userPicksApp: Boolean = false,
    val isSwipedScroll: Boolean = false
)

internal sealed interface PolicyDecision {
    data object Allow : PolicyDecision

    data class Forbid(val detail: String) : PolicyDecision

    data object Declined : PolicyDecision

    data class AskAboutApp(val app: ControlledApp, val canAllowAlways: Boolean) : PolicyDecision

    data class AskAboutAction(val subject: SensitiveSubject, val question: Question) :
        PolicyDecision
}

internal class ControlPolicy(private val approvals: Approvals) {
    fun review(request: ControlRequest): PolicyDecision {
        if (request.action.leavesApp()) return PolicyDecision.Allow
        return request.forbiddenBecause()?.let(PolicyDecision::Forbid)
            ?: reviewApp(request)
            ?: reviewWording(request)
            ?: PolicyDecision.Allow
    }

    private fun reviewApp(request: ControlRequest): PolicyDecision? {
        val app = request.app?.takeIf { request.needsAppApproval() } ?: return null
        return when (approvals.standing(request.task, app.packageName)) {
            AppStanding.ALLOWED -> null
            AppStanding.REFUSED -> PolicyDecision.Declined
            AppStanding.UNDECIDED -> PolicyDecision.AskAboutApp(app, !app.isSettings)
        }
    }

    private fun reviewWording(request: ControlRequest): PolicyDecision? {
        val question = request.takeIf { it.confirmSensitive || it.isInNotificationShade() }
            ?.sensitiveQuestion() ?: return null
        val subject = request.sensitiveSubject()
        val refused = approvals.isRefused(request.task, subject)
        return if (refused) {
            PolicyDecision.Declined
        } else {
            PolicyDecision.AskAboutAction(
                subject,
                question
            )
        }
    }
}

private fun PhoneAction.leavesApp(): Boolean = this is PhoneAction.PressKey &&
    when (key) {
        PhoneKey.HOME, PhoneKey.RECENTS, PhoneKey.NOTIFICATIONS, PhoneKey.QUICK_SETTINGS -> true
        PhoneKey.BACK, PhoneKey.ENTER -> false
    }

private fun ControlRequest.needsAppApproval(): Boolean = !userPicksApp &&
    (!onHomeOrSystemBar || action is PhoneAction.OpenApp || action is PhoneAction.OpenLink)

private fun ControlRequest.forbiddenBecause(): String? = when {
    action is PhoneAction.OpenLink && parseSafeLink(action.link) == null -> UNSAFE_LINK
    app == null && needsAppApproval() -> UNKNOWN_APP
    else -> app?.forbiddenBecause(needsAppApproval()) ?: touchForbiddenBecause()
}

private fun ControlledApp.forbiddenBecause(needsApproval: Boolean): String? = when {
    isApollo -> APOLLO
    isProtected || (isSystemUi && needsApproval) -> PROTECTED
    else -> null
}

private fun ControlRequest.touchForbiddenBecause(): String? {
    val entersText = action is PhoneAction.TypeText || action is PhoneAction.Perform
    val showsApollo = screenNamesApollo || element?.namesApollo() == true
    return when {
        !action.touchesElement() && !isSwipedScroll -> null
        isInNotificationShade() && mayWriteInField() -> SHADE
        app?.isSettings == true && showsApollo -> APOLLO_IN_SETTINGS
        !entersText -> null
        element == null -> UNKNOWN_FIELD
        element.isPasswordField() -> PASSWORD
        else -> null
    }
}

private fun ControlRequest.isInNotificationShade(): Boolean =
    onHomeOrSystemBar && app?.isSystemUi != false

private fun ControlRequest.mayWriteInField(): Boolean = when (action) {
    is PhoneAction.TypeText -> true
    is PhoneAction.Perform, is PhoneAction.PressKey -> element?.isEditable != false
    else -> false
}

private fun PhoneAction.touchesElement(): Boolean = when (this) {
    is PhoneAction.Tap,
    is PhoneAction.TypeText,
    is PhoneAction.Swipe,
    is PhoneAction.Perform
    -> true

    is PhoneAction.PressKey -> key == PhoneKey.ENTER

    is PhoneAction.OpenApp, is PhoneAction.OpenLink, is PhoneAction.Scroll -> false
}
