package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.pilot.Freedom
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.put

/** Takes what Dart's `PilotRules` tells. */
internal fun DesktopPilot.take(event: JsonObject) {
    fun field(name: String): JsonPrimitive = event.getValue(name).jsonPrimitive
    when (val name = field("event").content) {
        "started" -> start()
        "received" -> receive(field("message").content)
        "clockShowed" -> clockShowed(field("time").long)
        "userActed" -> userActed(UserInput.valueOf(field("input").content.uppercase()))
        "answered" -> answer(field("step").long, event.getValue("answer"))
        "freedom" -> freedom = Freedom.valueOf(field("freedom").content.uppercase())
        "display" -> display = ScreenArea(0, 0, field("width").int, field("height").int)
        else -> throw IllegalArgumentException("Unknown event: $name")
    }
}

/** The first step that Dart hasn't taken yet. Dart answers one with a number, in `step`. */
internal val DesktopPilot.firstStep
    get() = steps.first?.run {
        if (id == null) {
            content
        } else {
            buildJsonObject {
                put("step", id)
                content.forEach { (name, value) -> put(name, value) }
            }
        }
    }
