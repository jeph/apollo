package io.jeph.apollo.pilot

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject

class ClientEventsTest {
    private fun withoutId(event: String): JsonElement =
        JsonObject(Json.parseToJsonElement(event).jsonObject - "event_id")

    @Test
    fun shouldTellWhatBecameOfEachOrder() {
        val event = resultsEvent(
            listOf(
                OrderResult("a", Verdict.Done),
                OrderResult("b", Verdict.Missed(Miss.STALE)),
                OrderResult("c", Verdict.Skipped(Miss.EARLIER_FAILED))
            ),
            held = linkedSetOf("ctrl", "shift"),
            seconds = 1000.25
        )

        val expected = Json.parseToJsonElement(
            """{"type": "computer.command.results", "held_modifiers": ["ctrl", "shift"], "results": [
                {"command_id": "a", "status": "succeeded", "timestamp": 1000.25},
                {"command_id": "b", "status": "failed", "timestamp": 1000.25, "code": "stale_input"},
                {"command_id": "c", "status": "skipped", "timestamp": 1000.25,
                 "code": "earlier_failed"}
            ]}"""
        )
        assertEquals(expected, withoutId(event))
    }

    @Test
    fun shouldAnswerAToolWithAnyText() {
        val text = """"Grüße" \ 👋🏽""" + "\n"
        val event = toolResultEvent("call_1", ToolAnswer(isDone = false, text))

        val expected = Json.parseToJsonElement(
            """{"type": "tool.result.submit", "call_id": "call_1", "status": "failed",
                "output": "\"Grüße\" \\ 👋🏽\n"}"""
        )
        assertEquals(expected, withoutId(event))
    }

    @Test
    fun shouldGiveEveryEventItsOwnId() {
        assertNotEquals(audioClearEvent(), audioClearEvent())
    }
}
