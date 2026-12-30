from __future__ import annotations

import json
import time
from typing import TYPE_CHECKING

import pytest

from apollo_fake_voice.checks import http_adapter
from tests.calls import call_client

if TYPE_CHECKING:
    import aiohttp

RESETS_AT = 4_000_000_000
TELLING = '{"result": "At 8:15.", "said": []}'


def check_request(verdict: str = "told") -> call_client.Message:
    return {
        "model": "gpt-6-luna",
        "instructions": "Check whether the user has heard the result.",
        "input": [
            {
                "type": "message",
                "role": "user",
                "content": [{"type": "input_text", "text": TELLING}],
            }
        ],
        "text": {
            "format": {
                "type": "json_schema",
                "schema": {"type": "object", "properties": {verdict: {}}},
            }
        },
        "store": False,
        "stream": True,
    }


async def check(
    http: aiohttp.ClientSession, request: call_client.Message | None = None
) -> tuple[int, str]:
    async with http.post(
        http_adapter.CHECKS_PATH,
        json=request or check_request(),
        headers={"Authorization": "Bearer private"},
    ) as response:
        return response.status, await response.text()


async def queue(http: aiohttp.ClientSession, *checks: call_client.Message) -> int:
    payload = {"checks": list(checks)}
    async with http.post("/_control/checks", json=payload) as response:
        return response.status


def written(stream: str) -> call_client.Message:
    events = [
        json.loads(line.removeprefix("data: "))
        for line in stream.splitlines()
        if line.startswith("data: ")
    ]
    assert events[-1]["type"] == "response.completed"
    return dict(json.loads("".join(event.get("delta", "") for event in events)))


class TestCheck:
    @pytest.mark.parametrize("verdict", ["told", "outcome_told"])
    async def test_should_decide_as_scripted_and_then_that_nothing_was_told(
        self, verdict: str
    ) -> None:
        async with call_client.running_fake() as http:
            await queue(http, {"told": True})
            answers = [
                written((await check(http, check_request(verdict)))[1])
                for _ in range(2)
            ]

        assert answers == [
            {
                "missing": [],
                "told": True,
                "to_do": "",
                "outcome_told": True,
                "to_do_told": True,
            },
            {
                "missing": ["all of it"],
                "told": False,
                "to_do": "",
                "outcome_told": False,
                "to_do_told": False,
            },
        ]

    async def test_should_answer_late(self) -> None:
        async with call_client.running_fake() as http:
            await queue(http, {"delay": 0.2})
            started = time.monotonic()
            await check(http)

        assert time.monotonic() - started >= 0.2

    @pytest.mark.parametrize(
        ("refusal", "status", "words"),
        [
            ({"as": "not_signed_in"}, 401, "token_expired"),
            ({"as": "used_up", "resets_at": RESETS_AT}, 429, str(RESETS_AT)),
            ({"as": "refused", "message": "No such model"}, 400, "No such model"),
        ],
        ids=["not signed in", "used up", "refused"],
    )
    async def test_should_refuse_once(
        self, refusal: call_client.Message, status: int, words: str
    ) -> None:
        async with call_client.running_fake() as http:
            await queue(http, {"refuse": refusal})
            refused_status, body = await check(http)
            next_status, _ = await check(http)

        assert (refused_status, next_status) == (status, 200)
        assert words in body

    async def test_should_break_off(self) -> None:
        async with call_client.running_fake() as http:
            await queue(http, {"refuse": {"as": "broken_off"}})
            _, body = await check(http)

        assert "response.output_text.delta" in body
        assert "response.completed" not in body

    async def test_should_refuse_while_the_allowance_is_spent(self) -> None:
        async with call_client.running_fake() as http:
            spent = {"used_percent": 100, "resets_at": RESETS_AT}
            await http.post("/_control/usage", json=spent)

            assert (await check(http))[0] == 429

    async def test_should_log_a_check_without_its_sign_in(self) -> None:
        async with call_client.running_fake() as http:
            await check(http)
            async with http.get("/_control/checks") as response:
                logged = await response.json()
            await http.post("/_control/reset")
            async with http.get("/_control/checks") as response:
                after_reset = await response.json()

        assert logged == {
            "checks": [
                {
                    "model": "gpt-6-luna",
                    "asked": TELLING,
                    "headers": {
                        "authorization": True,
                        "chatgpt-account-id": False,
                        "openai-alpha": None,
                    },
                }
            ]
        }
        assert after_reset == {"checks": []}

    @pytest.mark.parametrize(
        "change",
        [
            {"store": True},
            {"stream": False},
            {"input": []},
            {"input": [{"content": [{"type": "input_image", "text": TELLING}]}]},
            {"text": {}},
            {"text": check_request("note")["text"]},
        ],
        ids=[
            "stored",
            "not streamed",
            "no input",
            "not a text",
            "no schema",
            "no verdict",
        ],
    )
    async def test_should_reject_what_chatgpt_or_apollo_never_does(
        self, change: call_client.Message
    ) -> None:
        async with call_client.running_fake() as http:
            assert (await check(http, check_request() | change))[0] == 400

    @pytest.mark.parametrize(
        "scripted",
        [
            {"text": "Settings."},
            {"told": "yes"},
            {"delay": -1},
            {"refuse": {"as": "bored"}},
        ],
    )
    async def test_should_reject_a_check_it_cannot_follow(
        self, scripted: call_client.Message
    ) -> None:
        async with call_client.running_fake() as http:
            assert await queue(http, scripted) == 400
