package io.jeph.apollo.pilot

import io.jeph.apollo.control.AppMatch
import io.jeph.apollo.control.NamedApp
import io.jeph.apollo.control.SafeLink
import io.jeph.apollo.control.UNSAFE_LINK
import io.jeph.apollo.control.matchApp
import io.jeph.apollo.control.parseSafeLink

private const val MAX_READING = 12_000
private const val OPEN_APP = "open_app"
private const val OPEN_LINK = "open_link"
private const val READ_SCREEN = "read_screen"
private const val NOT_AWAY = "Apollo's own window or the lock screen is open."
const val ONLY_FOR_USER = "Only the user may open Apollo."

/** [app] is the name of the one that opens it, if that is known. */
data class LinkOpening(val app: String? = null, val problem: String? = null)

/** What the tools need from the system. */
interface PilotDevice<App : NamedApp> {
    suspend fun installed(): List<App>

    /** Returns what went wrong, or null. */
    suspend fun open(app: App): String?

    suspend fun open(link: SafeLink): LinkOpening

    suspend fun read(): ToolAnswer
}

/** The tools of Skydive that the device itself answers. */
class PilotTools<App : NamedApp>(
    private val device: PilotDevice<App>,
    private val freedom: () -> Freedom
) {
    suspend fun use(tool: String, argument: String): ToolAnswer = when {
        !mayUse(tool) -> refused(NOT_AWAY)
        tool == OPEN_APP -> openApp(argument)
        tool == OPEN_LINK -> openLink(argument)
        else -> device.read().run { copy(text = text.take(MAX_READING)) }
    }

    /** Opening another app also leaves Apollo. */
    private fun mayUse(tool: String) = when (freedom()) {
        Freedom.USE -> true
        Freedom.LEAVE -> tool in CHANGING
        Freedom.NOTHING -> false
    }

    private suspend fun openApp(name: String): ToolAnswer =
        when (val match = matchApp(name, device.installed())) {
            is AppMatch.Unclear -> refused(match.explain(name))
            is AppMatch.Found if match.app.isApollo -> refused(ONLY_FOR_USER)
            is AppMatch.Found -> opened(match.app.names.first(), device.open(match.app))
        }

    private suspend fun openLink(text: String): ToolAnswer {
        val link = parseSafeLink(text) ?: return refused(UNSAFE_LINK)
        val opening = device.open(link)
        return opened(link.host ?: opening.app ?: "The link", opening.problem)
    }

    private fun opened(what: String, problem: String?) =
        if (problem == null) ToolAnswer(isDone = true, "$what is opening.") else refused(problem)

    private fun refused(why: String) = ToolAnswer(isDone = false, why)

    companion object {
        val NAMES = setOf(OPEN_APP, OPEN_LINK, READ_SCREEN)
        val CHANGING = setOf(OPEN_APP, OPEN_LINK)
    }
}
