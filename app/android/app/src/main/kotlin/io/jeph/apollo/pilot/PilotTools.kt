package io.jeph.apollo.pilot

import io.jeph.apollo.control.ActionRefused
import io.jeph.apollo.control.AndroidAction
import io.jeph.apollo.control.Attempt
import io.jeph.apollo.control.ControlTools
import io.jeph.apollo.control.DeviceHands
import io.jeph.apollo.control.forbiddenBecause

private const val MAX_READING = 12_000
private const val OPEN_APP = "open_app"
private const val OPEN_LINK = "open_link"
private const val READ_SCREEN = "read_screen"

internal data class ToolAnswer(val isDone: Boolean, val text: String)

/** The tools of Skydive that the phone itself answers. */
internal class PilotTools(
    private val tools: ControlTools,
    private val hands: DeviceHands,
    private val planner: PilotPlanner
) {
    suspend fun use(tool: String, argument: String): ToolAnswer = try {
        when (tool) {
            OPEN_APP -> open(AndroidAction.OpenApp(argument))
            OPEN_LINK -> open(AndroidAction.OpenLink(argument))
            else -> read()
        }
    } catch (refusal: ActionRefused) {
        ToolAnswer(isDone = false, refusal.detail ?: refusal.error.name)
    }

    private suspend fun open(action: AndroidAction): ToolAnswer {
        val sight = planner.look()
        val plan = planner.plan(action, sight)
        plan.forbiddenBecause(sight)?.let { return ToolAnswer(isDone = false, it) }
        return when (val attempt = hands.perform(plan.deed)) {
            Attempt.Done -> ToolAnswer(isDone = true, "${plan.target.orEmpty()} is opening.")
            is Attempt.Refused -> ToolAnswer(isDone = false, attempt.detail)
            is Attempt.Unsure -> ToolAnswer(isDone = false, attempt.detail)
            Attempt.Disturbed -> ToolAnswer(isDone = false, "The user touched the screen.")
        }
    }

    private suspend fun read(): ToolAnswer {
        val screen = tools.seen.share(planner.look())
        val text = listOfNotNull(screen.app, screen.elements).joinToString("\n")
        return ToolAnswer(isDone = true, text.take(MAX_READING))
    }

    companion object {
        val NAMES = setOf(OPEN_APP, OPEN_LINK, READ_SCREEN)
        val CHANGING = setOf(OPEN_APP, OPEN_LINK)
    }
}
