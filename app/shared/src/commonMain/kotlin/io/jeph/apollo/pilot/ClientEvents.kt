package io.jeph.apollo.pilot

import kotlin.uuid.Uuid
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

private fun clientEvent(type: String, fields: JsonObjectBuilder.() -> Unit = {}): String =
    buildJsonObject {
        put("type", type)
        put("event_id", Uuid.random().toString())
        fields()
    }.toString()

fun audioClearEvent(): String = clientEvent("audio_clear")

fun resultsEvent(results: List<OrderResult>, held: Set<String>, seconds: Double): String =
    clientEvent("computer.command.results") {
        putJsonArray("results") {
            results.forEach { result ->
                addJsonObject {
                    put("command_id", result.id)
                    put("status", result.verdict.status)
                    put("timestamp", seconds)
                    result.verdict.code?.let { put("code", it) }
                }
            }
        }
        putJsonArray("held_modifiers") { held.forEach { add(it) } }
    }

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

fun noteEvent(text: String): String = clientEvent("input.text.append") {
    put("text", text)
    put("source", "typed")
    put("submission_id", Uuid.random().toString())
}

fun toolResultEvent(callId: String, answer: ToolAnswer): String =
    clientEvent("tool.result.submit") {
        put("call_id", callId)
        put("status", if (answer.isDone) "succeeded" else "failed")
        put("output", answer.text)
    }
