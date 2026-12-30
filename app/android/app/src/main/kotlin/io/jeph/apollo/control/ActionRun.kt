package io.jeph.apollo.control

import kotlinx.coroutines.withTimeoutOrNull

private const val SHEET_STAYS = "Apollo's own window didn't close."
private const val CHANGED = "The screen changed before this could be done. Use the new list."
private const val IN_THE_WAY = "Apollo's own controls are in the way there."
private const val NOT_OPENED = "The app didn't come to the front."
private const val TOO_LONG = "The app took too long to answer. Look before doing it again."
private const val DISTURBED = "The user touched the screen meanwhile. Look before doing it again."
private const val USER_CHOOSES =
    "Android is asking the user which app opens this link. Only the user can choose there. " +
        "Tell them, and look again once they have."
private val SHOWING_SCREEN =
    setOf(AndroidControlError.STALE, AndroidControlError.NOT_FOUND, AndroidControlError.FAILED)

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
    val activity: ScreenActivity = ScreenActivity()
) {
    val planner = ActionPlanner(ports.apps)
    val seen = SeenScreen(ports.eyes)
}

/** Carries out one action, from finding its target to telling what became of the screen. */
internal class ActionRun(
    private val tools: ControlTools,
    private val order: ControlOrder,
    private val turn: Turn
) {
    private val ports = tools.ports
    private var now: Sight? = null
    private val announcement = Announcement(ports.marks)

    suspend fun outcome(awaitTurn: suspend () -> Unit): ControlOutcome = try {
        val plan = withTimeoutOrNull(ControlTiming.WAITING_MS) {
            awaitTurn()
            readyPlan()
        } ?: refuse(AndroidControlError.EXPIRED)
        carryOut(plan)
    } catch (refusal: ActionRefused) {
        ports.marks.finish(isDone = false)
        refused(refusal)
    }

    private suspend fun readyPlan(): Plan {
        val seen = tools.seen
        var previous: Plan? = null
        while (true) {
            val wasPaused = turn.isPaused
            turn.awaitResume()
            if (!ports.presence.hideSheet()) refuse(AndroidControlError.FAILED, SHEET_STAYS)
            if (order.action.worksOnScreen && seen.mayBeHidden(look())) {
                refuse(AndroidControlError.FORBIDDEN, HIDDEN_SCREEN)
            }
            ports.marks.awaitAnnounced()
            val sight = look()
            val plan = tools.planner.plan(order.action, sight, seen.latest, seen.pictured)
            if (wasPaused && previous?.hasTargetOf(plan) == false) {
                refuse(AndroidControlError.STALE, CHANGED)
            }
            plan.forbiddenBecause(sight)?.let { refuse(AndroidControlError.FORBIDDEN, it) }
            val mark = plan.mark(sight)
            if (wasPaused) announcement.forget()
            if (isClear(plan, mark) && announcement.covers(mark)) return plan
            previous = plan
        }
    }

    private suspend fun isClear(plan: Plan, mark: Mark?): Boolean {
        turn.showStep(plan.step())
        if (!ports.display.clear(plan.deed.fingertips, mark)) {
            refuse(AndroidControlError.FAILED, IN_THE_WAY)
        }
        return !turn.isPaused
    }

    private suspend fun look(): Sight {
        if (!ports.presence.isAway) refuse(AndroidControlError.CLOSED)
        val sight = tools.seen.look()
        if (!ports.presence.isAway) refuse(AndroidControlError.CLOSED)
        return sight.also { now = it }
    }

    private suspend fun carryOut(plan: Plan): ControlOutcome {
        val before = requireNotNull(now)
        tools.activity.forget()
        turn.begin()
        var attempt: Attempt = Attempt.Unsure(TOO_LONG)
        val _ = withTimeoutOrNull(ControlTiming.ACTING_MS) {
            attempt = perform(plan.deed)
            if (attempt == Attempt.Done) settle(plan.deed, before.screen)
        }
        if (attempt == Attempt.Disturbed) turn.disturbed()
        val after = look()
        return when (val result = attempt) {
            Attempt.Done -> done(plan, before, after)
            is Attempt.Refused -> refused(AndroidControlError.FAILED, result.detail, after)
            is Attempt.Unsure -> refused(AndroidControlError.INTERRUPTED, result.detail, after)
            Attempt.Disturbed -> refused(AndroidControlError.INTERRUPTED, DISTURBED, after)
        }
    }

    private suspend fun perform(deed: Deed): Attempt {
        var isDone = false
        ports.marks.begin()
        return try {
            ports.hands.perform(deed).also { isDone = it == Attempt.Done }
        } finally {
            ports.marks.finish(isDone)
        }
    }

    private suspend fun settle(deed: Deed, before: Screen) {
        if (deed !is Deed.Launch) return tools.activity.settle(Pace.ACTION)
        val _ = withTimeoutOrNull(Pace.APP_START.longestMs) {
            do {
                tools.activity.settle(Pace.APP_START)
                val screen = look().screen
            } while (!deed.isUp(before, screen) || screen.listed.isEmpty())
        }
    }

    private suspend fun done(plan: Plan, before: Sight, after: Sight): ControlOutcome {
        val futile = plan.failure(before, after)
        if (futile != null) return refused(AndroidControlError.FAILED, futile, after)
        val app = after.screen.packageName?.let(ports.apps::named)
        val userChooses = plan.letsUserPickApp && app?.isChooser == true
        val screen = if (userChooses) {
            ScreenDescription(app.label, USER_CHOOSES)
        } else {
            tools.seen.share(after)
        }
        return ControlOutcome.Done(plan.target, screen)
    }

    private fun Plan.failure(before: Sight, after: Sight): String? {
        val area = scrolled?.element?.area ?: before.display
        return when {
            action is AndroidAction.Scroll ->
                AT_THE_END.takeIf {
                    !tools.activity.scrolled &&
                        after.screen.standsStillSince(before.screen, area)
                }

            deed is Deed.Launch -> NOT_OPENED.takeIf { !deed.isUp(before.screen, after.screen) }

            else -> null
        }
    }

    private suspend fun refused(refusal: ActionRefused): ControlOutcome {
        val endedMeanwhile = turn.hasBegun && refusal.error == AndroidControlError.CLOSED
        val error = if (endedMeanwhile) AndroidControlError.INTERRUPTED else refusal.error
        return refused(error, refusal.detail, now.takeIf { error in SHOWING_SCREEN })
    }

    private suspend fun refused(error: AndroidControlError, detail: String?, sight: Sight?) =
        ControlOutcome.Refused(error, detail, sight?.let { tools.seen.share(it) })
}

private fun Deed.Launch.isUp(before: Screen, now: Screen) =
    now.packageName == app?.app?.packageName || now.packageName != before.packageName
