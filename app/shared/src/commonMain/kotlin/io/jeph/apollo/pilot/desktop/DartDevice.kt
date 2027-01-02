package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.NO_LINK_HANDLER
import io.jeph.apollo.control.NamedApp
import io.jeph.apollo.control.SafeLink
import io.jeph.apollo.pilot.LinkOpening
import io.jeph.apollo.pilot.PilotDevice
import io.jeph.apollo.pilot.ToolAnswer
import io.jeph.apollo.pilot.list
import io.jeph.apollo.pilot.text
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

private const val APP_GONE = "This app isn't there any more."
private const val NOT_OPENED = "The computer couldn't open it."
private const val NOT_SEEN = "The user hasn't let Apollo see the screen."
private const val NOT_READ = "The computer couldn't read the screen."

internal class ComputerApp(
    override val id: String,
    override val names: List<String>,
    override val isApollo: Boolean
) : NamedApp

/** Lets Dart use the computer's apps and read its screen. */
internal class DartDevice(private val steps: DartSteps) : PilotDevice<ComputerApp> {
    override suspend fun installed() =
        (steps.ask("listApps") as? JsonArray).orEmpty().map { it.jsonObject.toApp() }

    override suspend fun open(app: ComputerApp) =
        problemOf(steps.ask("openApp") { put("app", app.id) }, ifNotFound = APP_GONE)

    override suspend fun open(link: SafeLink): LinkOpening {
        val answer = steps.ask("openLink") { put("link", link.uri) }
        return LinkOpening(problem = problemOf(answer, ifNotFound = NO_LINK_HANDLER))
    }

    override suspend fun read(): ToolAnswer = when (val answer = steps.ask("readScreen")) {
        is JsonObject -> ToolAnswer(
            isDone = true,
            (listOfNotNull(answer.text("frontApp")) + answer.list("lines").map(::contentOf))
                .joinToString("\n")
        )

        else ->
            ToolAnswer(
                isDone = false,
                if (contentOf(answer) == "notAllowed") NOT_SEEN else NOT_READ
            )
    }
}

private fun JsonObject.toApp() = ComputerApp(
    id = getValue("id").jsonPrimitive.content,
    names = getValue("names").jsonArray.map(::contentOf),
    isApollo = getValue("isApollo").jsonPrimitive.boolean
)

private fun problemOf(answer: JsonElement, ifNotFound: String) = when {
    answer == JsonNull -> null
    contentOf(answer) == "notFound" -> ifNotFound
    else -> NOT_OPENED
}

private fun contentOf(text: JsonElement) = text.jsonPrimitive.content
