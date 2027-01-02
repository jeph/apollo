package io.jeph.apollo.pilot

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** NTP counts from 1900. */
private const val NTP_AHEAD_OF_UNIX_MS = 2_208_988_800_000L
private const val DEFAULT_SLEEP_MS = 100.0
private const val SHORTEST_CONFIRM_MS = 3_000L

internal const val PICTURE_TIME = "input_video_capture_ntp_ms"
internal const val COMMANDS = "computer.commands"
internal const val TOOL_CALL = "tool.call"

internal fun eventObject(message: String) = try {
    Json.parseToJsonElement(message) as? JsonObject
} catch (_: SerializationException) {
    null
}

/**
 * Returns null if the [message] isn't an event. [uptimeOf] converts the Unix time by WebRTC's clock
 * at which a picture was taken.
 */
fun readSkydiveEvent(message: String, uptimeOf: (Long) -> Long): SkydiveEvent? {
    val event = eventObject(message)
    return when (event?.text("type")) {
        COMMANDS -> SkydiveEvent.Commands(readyOrders(event, uptimeOf))
        TOOL_CALL -> toolCall(event)
        else -> event?.let { SkydiveEvent.Other }
    }
}

private fun toolCall(event: JsonObject): SkydiveEvent.ToolCall {
    val arguments = event["arguments"] as? JsonObject
    val first = arguments?.keys?.firstOrNull()
    return SkydiveEvent.ToolCall(
        callId = event.text("call_id").orEmpty(),
        name = event.text("name").orEmpty(),
        argument = first?.let(arguments::text).orEmpty()
    )
}

/** What can't be understood becomes [SkydiveCommand.Unknown], so that Skydive hears about it. */
private fun readyOrders(event: JsonObject, uptimeOf: (Long) -> Long): List<Order> =
    event.list("updates").filterIsInstance<JsonObject>()
        .filter { it.text("op") == "ready" }
        .mapNotNull { update ->
            val id = update.text("command_id") ?: return@mapNotNull null
            val command = update["command"] ?: return@mapNotNull null
            val seenAt = update.number(PICTURE_TIME)?.toLong()?.takeIf { it > 0 }
            Order(id, seenAt?.let { uptimeOf(it - NTP_AHEAD_OF_UNIX_MS) }, command(command.fields))
        }

private val JsonElement.fields get() = this as? JsonObject ?: JsonObject(emptyMap())

private fun command(json: JsonObject): SkydiveCommand {
    val type = json.text("type").orEmpty().removePrefix("computer.")
    return try {
        when (type) {
            "ink" -> SkydiveCommand.Draw(ink(json))
            "eraser", "clear", "annotations.clear" -> SkydiveCommand.Wipe
            "confirm" -> confirm(json)
            "confirm.cancel" -> SkydiveCommand.CancelConfirm
            "hangup" -> SkydiveCommand.HangUp
            "stop" -> SkydiveCommand.Stop
            else -> input(type, json) ?: SkydiveCommand.Unknown(type)
        }
    } catch (_: IllegalArgumentException) {
        SkydiveCommand.Unknown(type)
    }
}

private fun input(type: String, json: JsonObject): SkydiveCommand? = when (type) {
    "press" ->
        SkydiveCommand.Press(json.text("key") ?: json.anyText("character"))

    "hotkey" -> SkydiveCommand.Shortcut(requireNotNull(json.text("name")))

    "text" -> SkydiveCommand.Type(json.anyText("text"))

    "sleep" -> SkydiveCommand.Sleep((json.number("ms") ?: DEFAULT_SLEEP_MS).toLong())

    else -> pointing(type, json)
}

private fun pointing(type: String, json: JsonObject): SkydiveCommand? = when (type) {
    "move" -> SkydiveCommand.Move(step(json["x"]), step(json["y"]))

    "click" -> SkydiveCommand.Click(button(json))

    "drag" -> SkydiveCommand.Grab

    "hold" -> json.text("key")?.let(SkydiveCommand::HoldKey) ?: SkydiveCommand.Grab

    "release" -> SkydiveCommand.Release

    "scroll" ->
        SkydiveCommand.Scroll(json.number("dx")?.toInt() ?: 0, json.number("dy")?.toInt() ?: 0)

    else -> null
}

private fun button(json: JsonObject): MouseButton = when (json.text("button")) {
    "right" -> MouseButton.RIGHT
    "middle" -> MouseButton.MIDDLE
    else -> MouseButton.LEFT
}

private fun confirm(json: JsonObject): SkydiveCommand.Confirm {
    val at = json.list("at")
    return SkydiveCommand.Confirm(
        ms = (json.number("ms")?.toLong() ?: 0).coerceAtLeast(SHORTEST_CONFIRM_MS),
        x = step(at.getOrNull(0)),
        y = step(at.getOrNull(1)),
        what = listOf("title", "text", "action").firstNotNullOfOrNull(json::text).orEmpty()
    )
}

private fun ink(json: JsonObject) = InkCommand(
    tool = json.text("tool")?.lowercase() ?: "pen",
    gesture = json.text("gesture")?.lowercase(),
    points = json.list("points").map(::inkStep),
    color = json.text("color"),
    size = json.number("size")?.takeIf { it.isFinite() && it > 0 },
    text = json.text("text")
)

private fun inkStep(point: JsonElement): InkStep = when (point) {
    is JsonArray -> InkStep(step(point.getOrNull(0)), step(point.getOrNull(1)))

    is JsonObject -> InkStep(step(point["x"]), step(point["y"]))

    is JsonPrimitive -> {
        val steps = point.content.split(',').map(::writtenStep)
        require(steps.size == 2)
        InkStep(steps[0], steps[1])
    }
}
