package io.jeph.apollo.pilot

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

class SkydiveRecordingsTest {
    private val received = File(System.getProperty("skydive.recordings"))
        .listFiles { file -> file.extension == "json" }.orEmpty()
        .flatMap { Json.parseToJsonElement(it.readText()).jsonArray }
        .map { it.jsonObject }
        .filter { it.getValue("kind").jsonPrimitive.content == "event" }
        .map { it.getValue("data").toString() }

    @Test
    fun shouldUnderstandEveryCommandOfRealSessions() {
        val commands = received.map { readSkydiveEvent(it) { time -> time } }
            .filterIsInstance<SkydiveEvent.Commands>()
            .flatMap { it.orders }
            .map { it.command }

        assertTrue(commands.isNotEmpty())
        assertEquals(emptyList(), commands.filterIsInstance<SkydiveCommand.Unknown>())
    }
}
