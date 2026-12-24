package io.jeph.apollo.control

import kotlinx.coroutines.withTimeoutOrNull

private const val SHEET_STAYS = "Apollo's own window didn't close."
private const val CHANGED = "The screen changed before this could be done. Use the new list."
private const val IN_THE_WAY = "Apollo's own controls are in the way there."
private const val NOT_OPENED = "The app didn't come to the front."
private const val TOO_LONG = "The app took too long to answer. Look before doing it again."
private const val DISTURBED = "The user touched the screen meanwhile. Look before doing it again."
private const val HIDDEN_SCREEN =
    "This app hides its screen until the user allows Apollo to use it."
private const val USER_CHOOSES =
    "Android is asking the user which app opens this link. Only the user can choose there. " +
        "Tell them, and look again once they have."
private val SHOWING_SCREEN = setOf(PhoneError.STALE, PhoneError.NOT_FOUND, PhoneError.FAILED)

/** What an action knows and tells about the session it belongs to. */
internal interface Turn {
    val isPaused: Boolean
    val hasBegun: Boolean

    suspend fun awaitResume()

    fun showStep(text: String)

    /** From here on, the action may have had an effect. */
    fun begin()

    fun disturbed()
}

internal class ControlTools(
    val ports: ControlPorts,
    val policy: ControlPolicy,
    val approvals: Approvals,
    val activity: ScreenActivity = ScreenActivity()
) {
    val planner = ActionPlanner(ports.apps)
    val seen = SeenScreen(ports.eyes, ports.apps, approvals)
}

/** Carries out one action, from finding its target to telling what became of the screen. */
internal class ActionRun(
    private val tools: ControlTools,
    private val order: ControlOrder,
    private val turn: Turn
) {
    private val ports = tools.ports
    private val consent = Consent(order, tools.policy, tools.approvals, ports.display)
    private var now: Sight? = null

    suspend fun outcome(awaitTurn: suspend () -> Unit): PhoneOutcome = try {
        val plan = withTimeoutOrNull(ControlTiming.WAITING_MS) {
            awaitTurn()
            readyPlan()
        } ?: refuse(PhoneError.EXPIRED)
        carryOut(plan)
    } catch (refusal: ActionRefused) {
        refused(refusal)
    }

    private suspend fun readyPlan(): Plan {
        var previous: Plan? = null
        while (true) {
            turn.awaitResume()
            if (!ports.presence.hideSheet()) refuse(PhoneError.FAILED, SHEET_STAYS)
            val sight = look()
            val seen = tools.seen
            val plan = tools.planner.plan(order.action, sight, seen.latest, seen.pictured)
            if (previous?.hasTargetOf(plan) == false) refuse(PhoneError.STALE, CHANGED)
            if (consent.covers(plan, sight) && isClear(plan)) return plan
            previous = plan
        }
    }

    private suspend fun isClear(plan: Plan): Boolean {
        val deed = plan.deed
        turn.showStep(plan.step())
        if (deed is Deed.Touch && !ports.display.clear(deed.from)) {
            refuse(PhoneError.FAILED, IN_THE_WAY)
        }
        return !turn.isPaused
    }

    private suspend fun look(): Sight {
        if (!ports.presence.isAway) refuse(PhoneError.CLOSED)
        val sight = tools.seen.look()
        if (!ports.presence.isAway) refuse(PhoneError.CLOSED)
        return sight.also { now = it }
    }

    private suspend fun carryOut(plan: Plan): PhoneOutcome {
        val before = requireNotNull(now)
        tools.activity.forget()
        turn.begin()
        var attempt: Attempt = Attempt.Unsure(TOO_LONG)
        val _ = withTimeoutOrNull(ControlTiming.ACTING_MS) {
            attempt = ports.hands.perform(plan.deed)
            if (attempt == Attempt.Done) settle(plan.deed, before.screen)
        }
        if (attempt == Attempt.Disturbed) turn.disturbed()
        val after = look()
        return when (val result = attempt) {
            Attempt.Done -> done(plan, before, after)
            is Attempt.Refused -> refused(PhoneError.FAILED, result.detail, after)
            is Attempt.Unsure -> refused(PhoneError.INTERRUPTED, result.detail, after)
            Attempt.Disturbed -> refused(PhoneError.INTERRUPTED, DISTURBED, after)
        }
    }

    private suspend fun settle(deed: Deed, before: Screen) {
        if (deed !is Deed.Launch) return tools.activity.settle(Pace.ACTION)
        val _ = withTimeoutOrNull(Pace.APP_START.longestMs) {
            do {
                tools.activity.settle(Pace.APP_START)
                val screen = look().screen
                val isUp = screen.packageName == deed.app?.app?.packageName ||
                    screen.packageName != before.packageName
            } while (!isUp || screen.listed.isEmpty())
        }
    }

    private suspend fun done(plan: Plan, before: Sight, after: Sight): PhoneOutcome {
        val futile = plan.failure(before, after)
        if (futile != null) return refused(PhoneError.FAILED, futile, after)
        val app = after.screen.packageName?.let(ports.apps::named)
        val userChooses = plan.deed is Deed.Launch && plan.deed.app == null &&
            app?.isChooser == true
        val screen =
            if (userChooses) ScreenDescription(app.label, USER_CHOOSES) else describe(after)
        return PhoneOutcome.Done(plan.target, screen)
    }

    private fun Plan.failure(before: Sight, after: Sight): String? {
        val area = scrolled?.element?.area ?: before.display
        val stayed = after.screen.packageName == before.screen.packageName
        return when {
            action is PhoneAction.Scroll ->
                AT_THE_END.takeIf {
                    !tools.activity.scrolled &&
                        after.screen.standsStillSince(before.screen, area)
                }

            deed is Deed.Launch ->
                NOT_OPENED.takeIf {
                    stayed && after.screen.packageName != deed.app?.app?.packageName
                }

            else -> null
        }
    }

    private suspend fun refused(refusal: ActionRefused): PhoneOutcome {
        val endedMeanwhile = turn.hasBegun && refusal.error == PhoneError.CLOSED
        val error = if (endedMeanwhile) PhoneError.INTERRUPTED else refusal.error
        return refused(error, refusal.detail, now.takeIf { error in SHOWING_SCREEN })
    }

    private suspend fun refused(error: PhoneError, detail: String?, sight: Sight?) =
        PhoneOutcome.Refused(error, detail, sight?.let { describe(it) })

    private suspend fun describe(sight: Sight): ScreenDescription =
        tools.seen.share(sight, order.task)
            ?: ScreenDescription(sight.screen.description.app, HIDDEN_SCREEN)
}
