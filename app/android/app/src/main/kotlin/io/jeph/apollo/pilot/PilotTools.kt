package io.jeph.apollo.pilot

import io.jeph.apollo.control.ActionRefused
import io.jeph.apollo.control.AndroidAction
import io.jeph.apollo.control.Attempt
import io.jeph.apollo.control.ControlTools
import io.jeph.apollo.control.DeviceHands
import io.jeph.apollo.control.Plan

private const val MAX_READING = 12_000
private const val OPEN_APP = "open_app"
private const val OPEN_LINK = "open_link"
private const val READ_SCREEN = "read_screen"
private const val NOT_AWAY = "Apollo's own window or the lock screen is open."
private const val ONLY_FOR_USER = "Only the user may open Apollo."

internal data class ToolAnswer(val isDone: Boolean, val text: String)

/** The tools of Skydive that the phone itself answers. */
internal class PilotTools(
    private val tools: ControlTools,
    private val hands: DeviceHands,
    private val freedom: () -> Freedom
) {
    suspend fun use(tool: String, argument: String): ToolAnswer = try {
        when {
            !mayUse(tool) -> ToolAnswer(isDone = false, NOT_AWAY)
            tool == OPEN_APP -> open(tools.planner.openApp(AndroidAction.OpenApp(argument)))
            tool == OPEN_LINK -> open(tools.planner.openLink(AndroidAction.OpenLink(argument)))
            else -> read()
        }
    } catch (refusal: ActionRefused) {
        ToolAnswer(isDone = false, refusal.detail ?: refusal.error.name)
    }

    /** Opening another app also leaves Apollo. */
    private fun mayUse(tool: String) = when (freedom()) {
        Freedom.USE -> true
        Freedom.LEAVE -> tool in CHANGING
        Freedom.NOTHING -> false
    }

    private suspend fun open(plan: Plan): ToolAnswer {
        if (plan.app?.isApollo == true) return ToolAnswer(isDone = false, ONLY_FOR_USER)
        return when (val attempt = hands.perform(plan.deed)) {
            Attempt.Done -> ToolAnswer(isDone = true, "${plan.target.orEmpty()} is opening.")
            is Attempt.Refused -> ToolAnswer(isDone = false, attempt.detail)
            is Attempt.Unsure -> ToolAnswer(isDone = false, attempt.detail)
            Attempt.Disturbed -> ToolAnswer(isDone = false, "The user touched the screen.")
        }
    }

    private suspend fun read(): ToolAnswer {
        val screen = tools.seen.share(tools.seen.look())
        val text = listOfNotNull(screen.app, screen.elements).joinToString("\n")
        return ToolAnswer(isDone = true, text.take(MAX_READING))
    }

    companion object {
        val NAMES = setOf(OPEN_APP, OPEN_LINK, READ_SCREEN)
        val CHANGING = setOf(OPEN_APP, OPEN_LINK)
    }
}
