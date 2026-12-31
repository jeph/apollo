package io.jeph.apollo.pilot

import io.jeph.apollo.control.ActionRefused
import io.jeph.apollo.control.AndroidAction
import io.jeph.apollo.control.AndroidControlError
import io.jeph.apollo.control.ControlTools
import io.jeph.apollo.control.Plan
import io.jeph.apollo.control.Sight
import kotlinx.coroutines.delay

private const val FIELD_TAKES_MS = 1_500L
private const val LOOK_AGAIN_MS = 100L
private const val NOT_AWAY = "Apollo's own window or the lock screen is open."

/** Looks at the screen and plans on it, unless Pilot may not act there. */
internal class PilotPlanner(private val tools: ControlTools, private val mayAct: () -> Boolean) {
    suspend fun look(): Sight {
        if (!mayAct()) throw ActionRefused(AndroidControlError.CLOSED, NOT_AWAY)
        tools.ports.eyes.watch(true)
        return tools.seen.look()
    }

    suspend fun plan(action: AndroidAction, sight: Sight): Plan =
        tools.planner.plan(action, sight, seen = null, pictured = null)

    /** A field that has just been tapped takes a moment to get the cursor. */
    suspend fun planOnceFocused(action: AndroidAction): Pair<Plan, Sight> {
        repeat((FIELD_TAKES_MS / LOOK_AGAIN_MS).toInt()) {
            val sight = look()
            try {
                return plan(action, sight) to sight
            } catch (refusal: ActionRefused) {
                if (refusal.error != AndroidControlError.NOT_FOUND) throw refusal
            }
            delay(LOOK_AGAIN_MS)
        }
        val sight = look()
        return plan(action, sight) to sight
    }
}
