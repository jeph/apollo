package io.jeph.apollo.pilot

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** NTP counts from 1900. */
private const val NTP_AHEAD_OF_UNIX_MS = 2_208_988_800_000L
private const val DEFAULT_SLEEP_MS = 100.0
private const val SHORTEST_CONFIRM_MS = 3_000L

/**
 * What can't be understood becomes [SkydiveCommand.Unknown], so that Skydive hears about it.
 * [uptimeOf] converts the Unix time by WebRTC's clock at which a picture was taken.
 */
internal fun readyOrders(event: JSONObject, uptimeOf: (Long) -> Long): List<Order> =
    event.optJSONArray("updates").objects()
        .filter { it.optString("op") == "ready" && it.has("command") }
        .map { update ->
            val seenAt = update.optLong("input_video_capture_ntp_ms").takeIf { it > 0 }
            Order(
                update.getString("command_id"),
                seenAt?.let { uptimeOf(it - NTP_AHEAD_OF_UNIX_MS) },
                command(update.getJSONObject("command"))
            )
        }

internal fun command(json: JSONObject): SkydiveCommand {
    val type = json.optString("type").removePrefix("computer.")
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
    } catch (_: JSONException) {
        SkydiveCommand.Unknown(type)
    } catch (_: NumberFormatException) {
        SkydiveCommand.Unknown(type)
    }
}

private fun input(type: String, json: JSONObject): SkydiveCommand? = when (type) {
    "move" -> SkydiveCommand.Move(step(json.get("x")), step(json.get("y")))
    "click" -> SkydiveCommand.Click(json.optString("button") == "right")
    "drag" -> SkydiveCommand.Grab
    "hold" -> json.text("key")?.let(SkydiveCommand::HoldKey) ?: SkydiveCommand.Grab
    "release" -> SkydiveCommand.Release
    "scroll" -> SkydiveCommand.Scroll(json.optInt("dx"), json.optInt("dy"))
    "press" -> SkydiveCommand.Press(json.text("key") ?: json.getString("character"))
    "text" -> SkydiveCommand.Type(json.getString("text"))
    "sleep" -> SkydiveCommand.Sleep(json.optDouble("ms", DEFAULT_SLEEP_MS).toLong())
    else -> null
}

private fun confirm(json: JSONObject): SkydiveCommand.Confirm {
    val at = json.getJSONArray("at")
    return SkydiveCommand.Confirm(
        ms = json.optLong("ms").coerceAtLeast(SHORTEST_CONFIRM_MS),
        x = step(at.get(0)),
        y = step(at.get(1)),
        what = listOf("title", "text", "action").firstNotNullOfOrNull(json::text).orEmpty()
    )
}

private fun ink(json: JSONObject): InkCommand {
    val points = json.optJSONArray("points") ?: JSONArray()
    return InkCommand(
        tool = json.text("tool")?.lowercase() ?: "pen",
        gesture = json.text("gesture")?.lowercase(),
        points = (0 until points.length()).map { inkStep(points.get(it)) },
        color = json.text("color"),
        size = json.optDouble("size").takeIf { it.isFinite() && it > 0 },
        text = json.text("text")
    )
}

private fun inkStep(point: Any): InkStep {
    val (x, y) = when (point) {
        is JSONArray -> listOf(point.get(0), point.get(1))
        is JSONObject -> listOf(point.get("x"), point.get("y"))
        else -> point.toString().split(',').also { if (it.size != 2) throw JSONException("point") }
    }
    return InkStep(step(x), step(y))
}

private fun step(value: Any): Step = when (value) {
    is JSONObject ->
        if (value.has("relative")) {
            Step(value.getDouble("relative"), isRelative = true)
        } else {
            Step(value.getDouble("absolute"))
        }

    is Number -> Step(value.toDouble())

    else -> value.toString().trim().let { Step(it.toDouble(), it.first() in "+-") }
}

private fun JSONObject.text(name: String): String? =
    if (isNull(name)) null else optString(name).ifEmpty { null }

private fun JSONArray?.objects(): List<JSONObject> =
    if (this == null) emptyList() else (0 until length()).map(::getJSONObject)
