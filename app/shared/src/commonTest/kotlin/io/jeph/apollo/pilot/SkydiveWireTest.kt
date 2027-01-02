package io.jeph.apollo.pilot

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class SkydiveWireTest {
    private fun event(json: String) = readSkydiveEvent(json) { it }

    private fun read(command: String): SkydiveCommand {
        val event = event(
            """{"type": "computer.commands",
                "updates": [{"op": "ready", "command_id": "a", "command": $command}]}"""
        )
        return (event as SkydiveEvent.Commands).orders.single().command
    }

    @Test
    fun shouldOnlyTakeOrdersThatAreReady() {
        val event = event(
            """{"type": "computer.commands", "batch_seq": 2, "updates": [
                {"op": "begin", "command_id": "a", "command_type": "computer.ink"},
                {"op": "ready", "command_id": "b", "input_video_capture_ntp_ms": 2208988801000,
                 "command": {"type": "computer.click", "button": "left"}},
                {"op": "ready", "command_id": "c", "input_video_capture_ntp_ms": 0,
                 "command": {"type": "computer.click", "button": "right"}}
            ]}"""
        )

        val expected = SkydiveEvent.Commands(
            listOf(
                Order("b", 1_000, SkydiveCommand.Click(MouseButton.LEFT)),
                Order("c", null, SkydiveCommand.Click(MouseButton.RIGHT))
            )
        )
        assertEquals(expected, event)
    }

    @Test
    fun shouldAnswerEveryOrderThatCanBeAnswered() {
        val event = event(
            """{"type": "computer.commands", "updates": [
                null,
                {"op": "ready", "command": {"type": "computer.release"}},
                {"op": "ready", "command_id": "a", "command": "computer.release"},
                {"op": "ready", "command_id": "b", "command": {"type": "computer.release"}}
            ]}"""
        )

        val expected = SkydiveEvent.Commands(
            listOf(
                Order("a", null, SkydiveCommand.Unknown("")),
                Order("b", null, SkydiveCommand.Release)
            )
        )
        assertEquals(expected, event)
    }

    @Test
    fun shouldReadTheFirstArgumentOfAToolCall() {
        assertEquals(
            SkydiveEvent.ToolCall("call_1", "open_app", "Café \"Zoë\""),
            event(
                """{"type": "tool.call", "call_id": "call_1", "name": "open_app",
                    "arguments": {"app": "Café \"Zoë\"", "why": "asked"}}"""
            )
        )
    }

    @Test
    fun shouldTellOtherEventsFromWhatIsNoEvent() {
        assertEquals(SkydiveEvent.Other, event("""{"type": "input.accepted", "new": [1, null]}"""))
        assertEquals(SkydiveEvent.Other, event("{}"))
        assertNull(event("""{"type": "computer.comm"""))
        assertNull(event("""["computer.commands"]"""))
    }

    @Test
    fun shouldReadWhatOnlyAComputerHas() {
        assertEquals(
            listOf(SkydiveCommand.Shortcut("spotlight"), SkydiveCommand.Click(MouseButton.MIDDLE)),
            listOf(
                """{"type":"computer.hotkey","name":"spotlight"}""",
                """{"type":"computer.click","button":"middle"}"""
            ).map(::read)
        )
    }

    @Test
    fun shouldReadNumbersHoweverTheyAreWritten() {
        assertEquals(
            listOf(
                SkydiveCommand.Sleep(700),
                SkydiveCommand.Sleep(100),
                SkydiveCommand.Scroll(0, -350),
                SkydiveCommand.Confirm(4_500, Step(1.0), Step(20.0), "Send")
            ),
            listOf(
                """{"type":"computer.sleep","ms":7e2}""",
                """{"type":"computer.sleep"}""",
                """{"type":"computer.scroll","dy":-350.9}""",
                """{"type":"computer.confirm","at":["1",20.0],"ms":4500.0,"title":"Send"}"""
            ).map(::read)
        )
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
                """{"type":"computer.text","text":null}"""
            ).map(::read)
        )
    }
}
