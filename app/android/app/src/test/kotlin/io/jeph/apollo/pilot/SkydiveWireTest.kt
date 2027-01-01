package io.jeph.apollo.pilot

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

class SkydiveWireTest {
    private fun read(json: String) = command(JSONObject(json))

    @Test
    fun shouldOnlyTakeOrdersThatAreReady() {
        val event = JSONObject(
            """{"updates": [
                {"op": "begin", "command_id": "a", "command_type": "computer.ink"},
                {"op": "ready", "command_id": "b", "input_video_capture_ntp_ms": 2208988801000,
                 "command": {"type": "computer.click", "button": "left"}}
            ]}"""
        )

        val expected = Order("b", 1_000, SkydiveCommand.Click(isSecondary = false))
        assertEquals(listOf(expected), readyOrders(event) { it })
    }

    @Test
    fun shouldReadWhereThePointerGoes() {
        assertEquals(
            SkydiveCommand.Move(Step(12.5), Step(-30.0, isRelative = true)),
            read("""{"type":"computer.move","x":{"absolute":12.5},"y":{"relative":-30}}""")
        )
    }

    @Test
    fun shouldAlwaysLeaveTimeToCancelAConfirmation() {
        assertEquals(
            SkydiveCommand.Confirm(3_000, Step(642.0), Step(936.0), "send message"),
            read("""{"type":"computer.confirm","at":[642,936],"ms":0,"action":"send message"}""")
        )
    }

    @Test
    fun shouldReadTextWithSymbolsAndEmoji() {
        assertEquals(
            SkydiveCommand.Type("""Grüße 👋🏽 "ok" \\"""),
            read("""{"type":"computer.text","text":"Grüße 👋🏽 \"ok\" \\\\"}""")
        )
    }

    @Test
    fun shouldReadInkWithRelativePoints() {
        val expected = InkCommand(
            "pen",
            "stroke",
            listOf(
                InkStep(Step(40.0), Step(120.0)),
                InkStep(Step(5.0, isRelative = true), Step(-3.0, isRelative = true))
            ),
            "red",
            6.0,
            null
        )
        assertEquals(
            SkydiveCommand.Draw(expected),
            read(
                """{"type":"computer.ink","tool":"pen","gesture":"stroke",
                    "points":["40,120","+5,-3"],"color":"red","size":6}"""
            )
        )
    }

    @Test
    fun shouldTurnWhatItCannotReadIntoAnUnknownCommand() {
        assertEquals(
            listOf("teleport", "ink", "move", "text").map(SkydiveCommand::Unknown),
            listOf(
                """{"type":"computer.teleport"}""",
                """{"type":"computer.ink","points":["40"]}""",
                """{"type":"computer.move","x":{"absolute":"left"},"y":{"absolute":1}}""",
                """{"type":"computer.text"}"""
            ).map(::read)
        )
    }
}
