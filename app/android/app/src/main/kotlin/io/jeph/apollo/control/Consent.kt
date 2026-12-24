package io.jeph.apollo.control

private const val REFUSED_BEFORE = "The user has refused this for the current task."
private const val APP_REFUSED = "The user doesn't want Apollo to control this app."
private const val ACTION_REFUSED = "The user doesn't want Apollo to do this."
private const val NOT_SHOWN = "Android didn't show the question to the user."

/** What the user agrees to for one action. */
internal class Consent(
    private val order: ControlOrder,
    private val policy: ControlPolicy,
    private val approvals: Approvals,
    private val display: ControlDisplay
) {
    private var confirmed: PolicyDecision? = null

    /** Returns false if the user had to be asked, since the screen may have changed meanwhile. */
    suspend fun covers(plan: Plan, now: Sight): Boolean {
        val decision = policy.review(order.request(plan, now))
        val isCovered = decision == PolicyDecision.Allow || decision == confirmed
        if (!isCovered) settle(decision)
        return isCovered
    }

    private suspend fun settle(decision: PolicyDecision) = when (decision) {
        PolicyDecision.Allow -> Unit
        is PolicyDecision.Forbid -> refuse(PhoneError.FORBIDDEN, decision.detail)
        PolicyDecision.Declined -> refuse(PhoneError.DECLINED, REFUSED_BEFORE)
        is PolicyDecision.AskAboutApp -> askAbout(decision)
        is PolicyDecision.AskAboutAction -> askAbout(decision)
    }

    private suspend fun askAbout(decision: PolicyDecision.AskAboutApp) {
        val app = decision.app
        val question = Question.ControlApp(app.label, offersAlways = decision.canAllowAlways)
        when (display.ask(question)) {
            Answer.ALLOW -> approvals.allowForTask(order.task, app)

            Answer.ALWAYS_ALLOW -> approvals.allowAlways(order.task, app)

            Answer.REFUSE -> {
                approvals.refuse(order.task, app)
                refuse(PhoneError.DECLINED, APP_REFUSED)
            }

            Answer.WITHDRAWN -> refuse(PhoneError.FAILED, NOT_SHOWN)
        }
    }

    private suspend fun askAbout(decision: PolicyDecision.AskAboutAction) {
        when (display.ask(decision.question)) {
            Answer.ALLOW, Answer.ALWAYS_ALLOW -> confirmed = decision

            Answer.REFUSE -> {
                approvals.refuse(order.task, decision.subject)
                refuse(PhoneError.DECLINED, ACTION_REFUSED)
            }

            Answer.WITHDRAWN -> refuse(PhoneError.FAILED, NOT_SHOWN)
        }
    }
}

private fun ControlOrder.request(plan: Plan, now: Sight) = ControlRequest(
    task = task,
    action = action,
    app = plan.app,
    element = plan.facts(),
    onHomeOrSystemBar = plan.onHomeOrSystemBar,
    screenNamesApollo = plan.app?.isSettings == true && namesApollo(now.texts(plan)),
    confirmSensitive = confirmSensitive,
    userPicksApp = plan.deed is Deed.Launch && plan.deed.app == null,
    isSwipedScroll = action is PhoneAction.Scroll && plan.deed is Deed.Touch
)

private fun Sight.texts(plan: Plan): List<String> = listOfNotNull(plan.element?.rowLabel) +
    screen.listed.values.flatMap { (_, element) ->
        listOfNotNull(element.label, element.value, element.hint) + element.actions.keys
    }
