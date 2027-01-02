from __future__ import annotations

import asyncio

import pytest

from tests.calls import call_client
from tests.skydive import pilot_client

type Message = pilot_client.Message

CLICK: Message = {"type": "computer.click", "button": "left"}
ENTER: Message = {"type": "computer.press", "key": "enter"}
CONFIRM: Message = {
    "type": "computer.confirm",
    "at": [550.0, 950.0],
    "ms": 5000.0,
    "action": "send message",
}
CANCEL: Message = {"type": "computer.confirm.cancel"}
DONE: Message = {"status": "succeeded"}
BLOCKED: Message = {"status": "failed", "code": "blocked"}


def order(*commands: Message, **fields: object) -> Message:
    return {"do": "order", "commands": list(commands), **fields}


def updates_in(batch: Message) -> list[Message]:
    updates = batch["updates"]
    assert isinstance(updates, list)
    return [{str(name): item for name, item in update.items()} for update in updates]


def ids_in(batch: Message) -> list[str]:
    return [str(update["command_id"]) for update in updates_in(batch)]


def commands_in(batch: Message) -> list[object]:
    return [update["command"] for update in updates_in(batch)]


def picture_of(event: Message) -> float:
    return call_client.number(event, "updates", 0, "input_video_capture_ntp_ms")


class TestOrders:
    async def test_should_go_on_once_everything_has_a_result(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(
                order(CLICK, ENTER),
                {"do": "call_tool", "name": "read_screen"},
                {"do": "wait_for_results"},
                order(CANCEL),
            )
            await client.start()
            [first] = await client.wait_for("computer.commands")
            [call] = await client.wait_for("tool.call")
            click, press = ids_in(first)
            client.answer_commands(
                "mine-1",
                **{click: DONE, press: BLOCKED},
            )
            await client.wait_for("input.accepted")
            await asyncio.sleep(0.1)
            before = len(client.of_kind("computer.commands"))
            client.send(
                "tool.result.submit",
                "mine-2",
                call_id=call["call_id"],
                status="succeeded",
                output="",
            )
            _, second = await client.wait_for("computer.commands", 2)
            session = await client.inspect()

        assert before == 1
        assert commands_in(second) == [CANCEL]
        assert session["commands"] == [
            {"id": click, "command": CLICK, "status": "succeeded"},
            {"id": press, "command": ENTER, "status": "failed", "code": "blocked"},
            {"id": ids_in(second)[0], "command": CANCEL, "status": None},
        ]
        assert session["tools"] == [
            {
                "id": call["call_id"],
                "name": "read_screen",
                "arguments": {},
                "status": "succeeded",
                "output": "",
            }
        ]

    async def test_should_let_others_overtake_a_late_order(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(order(CLICK, delay=0.3), order(ENTER))
            await client.start()
            early, late = await client.wait_for("computer.commands", 2)

        assert commands_in(early) == [ENTER]
        assert commands_in(late) == [CLICK]
        assert (early["batch_seq"], late["batch_seq"]) == (2, 1)

    async def test_should_decide_on_the_picture_it_is_told_to(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(
                {"do": "wait_for_picture"},
                {"do": "wait", "seconds": 1.5},
                order(CLICK),
                order(CLICK, seen_ago=0.5),
                order(CLICK, seen_ago=60),
                order(CLICK, seen_ago=None),
            )
            await client.start()
            batches = await client.wait_for("computer.commands", 4)
            async with await client.get("pictures") as response:
                seen = (await response.json())["pictures"]

        taken = [picture["taken_ntp_ms"] for picture in seen]
        latest, older, oldest, unknown = map(picture_of, batches)
        assert latest in taken
        assert older in taken
        assert latest - older >= 500
        assert oldest == next(time for time in taken if time is not None)
        assert unknown == 0

    async def test_should_decide_on_a_picture_from_after_the_last_result(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(
                order(CLICK),
                {"do": "wait_for_results"},
                {"do": "wait_for_picture"},
                order(CLICK),
            )
            await client.start()
            [first] = await client.wait_for("computer.commands")
            session = await client.wait_for_pictures(90)
            latest = call_client.number(session, "pictures", "latest", "taken_ntp_ms")
            client.answer_commands("mine-1", **{ids_in(first)[0]: DONE})
            _, second = await client.wait_for("computer.commands", 2)

        assert picture_of(second) > latest

    async def test_should_type_a_space_although_it_has_no_pieces(self) -> None:
        space: Message = {"type": "computer.text", "text": " "}
        async with pilot_client.client_at_fake() as client:
            await client.queue(order(space, in_pieces=True))
            await client.start()
            [batch] = await client.wait_for("computer.commands")

        assert commands_in(batch) == [space]

    async def test_should_wait_for_the_user_and_for_a_cue(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(
                {"do": "wait_for_input"},
                order(CLICK),
                {"do": "wait_for_cue"},
                order(ENTER),
            )
            async with client.http.post("/_control/skydive/cue") as too_early:
                pass
            await client.start()
            await asyncio.sleep(0.1)
            unasked = client.of_kind("computer.commands")
            client.send("input.text.append", "mine-1", text="Tap it", source="typed")
            await client.wait_for("computer.commands")
            async with client.http.post("/_control/skydive/cue") as response:
                cued = await response.json()
            await client.wait_for("computer.commands", 2)

        assert too_early.status == 404
        assert unasked == []
        assert cued == {"session_id": client.id}


class TestConfirmations:
    async def test_should_not_wait_for_a_confirmation_that_was_carried_out(
        self,
    ) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(
                order(CONFIRM), {"do": "wait_for_results"}, order(CANCEL)
            )
            await client.start()
            first, second = await client.wait_for("computer.commands", 2)

        assert commands_in(first) == [CONFIRM]
        assert commands_in(second) == [CANCEL]

    @pytest.mark.parametrize(
        ("result", "answer"),
        [
            (DONE, "Unexpected command result output."),
            ({"status": "skipped"}, "Expected a valid computer-profile event."),
            ({"status": "skipped", "code": "review_cancelled"}, None),
        ],
    )
    async def test_should_take_only_the_result_of_a_declined_one(
        self, result: Message, answer: str | None
    ) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(order(CONFIRM))
            await client.start()
            [batch] = await client.wait_for("computer.commands")
            client.answer_commands("mine-1", **{ids_in(batch)[0]: result})
            await pilot_client.until(lambda: len(client.events) == 3)

        reply = client.events[-1]
        if answer is None:
            assert reply["type"] == "input.accepted"
        else:
            assert call_client.field(reply, "error", "message") == answer
            assert call_client.field(reply, "error", "client_event_id") == "mine-1"


class TestResults:
    async def test_should_reject_a_second_result_and_keep_the_first(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(order(CLICK))
            await client.start()
            [batch] = await client.wait_for("computer.commands")
            [click] = ids_in(batch)
            client.answer_commands("mine-1", **{click: DONE})
            client.answer_commands("mine-1-again", **{click: DONE})
            client.answer_commands("mine-2", **{click: BLOCKED})
            client.answer_commands("mine-3", cmd_nobody_gave=DONE)
            client.send(
                "tool.result.submit",
                "mine-4",
                call_id="call_nobody_made",
                status="succeeded",
                output="",
            )
            errors = await client.wait_for("error", 3)
            session = await client.inspect()

        assert [call_client.field(error, "error") for error in errors] == [
            {
                "type": "invalid_request_error",
                "code": code,
                "message": message,
                "param": None,
                "client_event_id": event_id,
            }
            for code, message, event_id in (
                ("invalid_result", "Conflicting command result.", "mine-2"),
                ("unknown_command", "Command was not issued.", "mine-3"),
                ("unknown_call", "Tool call is not awaiting a result.", "mine-4"),
            )
        ]
        assert call_client.field(session, "commands", 0, "status") == "succeeded"


class TestTheEnd:
    async def test_should_say_why_it_closes(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue({"do": "end", "reason": "server_closed"}, order(CLICK))
            await client.start()
            [closed] = await client.wait_for("session.closed")
            ended_by = await client.wait_for_end()
            await pilot_client.until(lambda: client.channel.readyState == "closed")

        assert closed["reason"] == "server_closed"
        assert ended_by == "server_closed"
        assert client.of_kind("computer.commands") == []

    async def test_should_close_when_the_client_asks_for_it(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue({"do": "wait_for_cue"})
            await client.start()
            client.send("session.close", "mine-1")
            [closed] = await client.wait_for("session.closed")
            ended_by = await client.wait_for_end()
            await pilot_client.until(lambda: client.channel.readyState == "closed")

        assert (closed["reason"], closed["client_event_id"]) == (
            "client_closed",
            "mine-1",
        )
        assert ended_by == "client_closed"

    async def test_should_vanish_without_a_goodbye(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.queue(order(CLICK, delay=5), {"do": "drop"})
            await client.start()
            ended_by = await client.wait_for_end()

        assert ended_by == "dropped"
        assert [event["type"] for event in client.events] == ["session.created"]


class TestScripts:
    async def test_should_send_any_other_event_as_it_is(self) -> None:
        check: Message = {
            "type": "computer.safety.finished",
            "check_id": "check_1",
            "outcome": "blocked",
            "explanation": "It deletes everything.",
        }
        async with pilot_client.client_at_fake() as client:
            await client.queue({"do": "send", "message": check})
            await client.start()
            [finished] = await client.wait_for("computer.safety.finished")

        assert finished == {"event_id": finished["event_id"], **check}

    @pytest.mark.parametrize(
        ("step", "problem"),
        [
            ({"do": "tap"}, "Unknown 'do' value 'tap'"),
            (order({"type": "click"}), "must start with 'computer.'"),
            (order(CLICK, seen_ago=-1), "'seen_ago'"),
            (order(CLICK, late=1), "Unknown field 'late'"),
            ({"do": "send", "message": {}}, "'type'"),
            ({"do": "call_tool"}, "'name'"),
        ],
    )
    async def test_should_say_what_is_wrong_with_a_script(
        self, step: Message, problem: str
    ) -> None:
        async with pilot_client.client_at_fake() as client:
            response = await client.queue(step)
            body = await response.text()

        assert response.status == 400
        assert problem in body
