package io.jeph.apollo.pilot

import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

internal fun clientEvent(type: String, vararg fields: Pair<String, Any>): JSONObject {
    val event = JSONObject().put("type", type).put("event_id", UUID.randomUUID().toString())
    fields.forEach { (name, value) -> event.put(name, value) }
    return event
}

internal fun resultsEvent(
    results: List<OrderResult>,
    held: Set<String>,
    seconds: Double
): JSONObject = clientEvent(
    "computer.command.results",
    "results" to JSONArray(
        results.map { result ->
            val verdict = result.verdict
            JSONObject()
                .put("command_id", result.id)
                .put("status", verdict.status)
                .put("timestamp", seconds)
                .putOpt("code", verdict.code)
        }
    ),
    "held_modifiers" to JSONArray(held)
)

private val Verdict.status
    get() = when (this) {
        Verdict.Done -> "succeeded"
        is Verdict.Skipped -> "skipped"
        is Verdict.Missed -> "failed"
    }

private val Verdict.code
    get() = when (this) {
        Verdict.Done -> null
        is Verdict.Skipped -> why.code
        is Verdict.Missed -> miss.code
    }

internal fun noteEvent(text: String): JSONObject = clientEvent(
    "input.text.append",
    "text" to text,
    "source" to "typed",
    "submission_id" to UUID.randomUUID().toString()
)

internal fun toolResultEvent(callId: String, answer: ToolAnswer): JSONObject = clientEvent(
    "tool.result.submit",
    "call_id" to callId,
    "status" to if (answer.isDone) "succeeded" else "failed",
    "output" to answer.text
)
