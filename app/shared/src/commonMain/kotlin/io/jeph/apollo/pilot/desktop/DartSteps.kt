package io.jeph.apollo.pilot.desktop

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What Dart's `ComputerPilot` has to do. Each step has its name in `do`. */
internal typealias DartSteps = Outbox<JsonObject, JsonElement>

internal fun DartSteps.tell(what: String, details: JsonObjectBuilder.() -> Unit = {}) =
    tell(step(what, details))

internal suspend fun DartSteps.ask(
    what: String,
    details: JsonObjectBuilder.() -> Unit = {}
): JsonElement = ask(step(what, details))

private fun step(what: String, details: JsonObjectBuilder.() -> Unit) = buildJsonObject {
    put("do", what)
    details()
}
