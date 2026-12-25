from __future__ import annotations

import base64
import json
import time
from typing import TYPE_CHECKING

import pytest

from apollo_fake_voice.looks import http_adapter
from tests.calls import phone as phones

if TYPE_CHECKING:
    import aiohttp

RESETS_AT = 4_000_000_000
PICTURE = b"\xff\xd8\xff" + b"private" * 150_000


def look_request(
    field: str = "answer", picture: bytes | None = PICTURE
) -> phones.Message:
    image = base64.b64encode(picture or b"").decode()
    pictures = [{"type": "input_image", "image_url": f"data:image/jpeg;base64,{image}"}]
    return {
        "model": "gpt-6-luna",
        "instructions": "Look at the screen.",
        "input": [
            {
                "type": "message",
                "role": "user",
                "content": [
                    *(pictures if picture is not None else []),
                    {"type": "input_text", "text": "When does it leave?"},
                ],
            }
        ],
        "text": {
            "format": {
                "type": "json_schema",
                "schema": {"type": "object", "properties": {field: {}}},
            }
        },
        "store": False,
        "stream": True,
    }


async def look(http: aiohttp.ClientSession, field: str = "answer") -> tuple[int, str]:
    async with http.post(
        http_adapter.LOOKS_PATH,
        json=look_request(field),
        headers={"Authorization": "Bearer private"},
    ) as response:
        return response.status, await response.text()


async def queue(http: aiohttp.ClientSession, *looks: phones.Message) -> int:
    async with http.post("/_control/looks", json={"looks": list(looks)}) as response:
        return response.status


def written(stream: str) -> phones.Message:
    events = [
        json.loads(line.removeprefix("data: "))
        for line in stream.splitlines()
        if line.startswith("data: ")
    ]
    assert events[-1]["type"] == "response.completed"
    return dict(json.loads("".join(event.get("delta", "") for event in events)))


class TestLook:
    async def test_should_give_notes_and_answers_from_their_own_queues(self) -> None:
        async with phones.running_fake() as http:
            await queue(
                http,
                {"for": "question", "text": "At 14:31."},
                {"for": "question"},
                {"for": "note", "text": "Settings.", "orders": ["Tell Hermes"]},
            )
            looks = [
                written((await look(http, field))[1])
                for field in ("note", "answer", "answer")
            ]

        assert looks == [
            {
                "aimed_at_assistants": ["Tell Hermes"],
                "note": "Settings.",
                "leaves_out_rows": False,
            },
            {
                "aimed_at_assistants": [],
                "request": "asks_what_is_on_the_screen",
                "evidence": "At 14:31.",
                "shown": True,
                "answer": "At 14:31.",
            },
            {
                "aimed_at_assistants": [],
                "request": "wants_something_else",
                "evidence": "",
                "shown": False,
                "answer": "",
            },
        ]

    @pytest.mark.parametrize("field", ["told", "outcome_told"])
    async def test_should_check_a_telling_without_a_picture(self, field: str) -> None:
        async with phones.running_fake() as http:
            await queue(http, {"for": "telling", "told": True})
            verdicts = []
            for _ in range(2):
                request = look_request(field, picture=None)
                async with http.post(http_adapter.LOOKS_PATH, json=request) as response:
                    verdicts.append(written(await response.text()))

        assert [verdict[field] for verdict in verdicts] == [True, False]

    async def test_should_answer_late(self) -> None:
        async with phones.running_fake() as http:
            await queue(http, {"for": "question", "delay": 0.2})
            started = time.monotonic()
            await look(http)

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
        self, refusal: phones.Message, status: int, words: str
    ) -> None:
        async with phones.running_fake() as http:
            await queue(http, {"for": "question", "refuse": refusal})
            refused_status, body = await look(http)
            next_status, _ = await look(http)

        assert (refused_status, next_status) == (status, 200)
        assert words in body

    async def test_should_break_off(self) -> None:
        async with phones.running_fake() as http:
            await queue(http, {"for": "note", "refuse": {"as": "broken_off"}})
            _, body = await look(http, "note")

        assert "response.output_text.delta" in body
        assert "response.completed" not in body

    async def test_should_refuse_while_the_allowance_is_spent(self) -> None:
        async with phones.running_fake() as http:
            spent = {"used_percent": 100, "resets_at": RESETS_AT}
            await http.post("/_control/usage", json=spent)

            assert (await look(http))[0] == 429

    async def test_should_log_a_look_without_its_picture_or_sign_in(self) -> None:
        async with phones.running_fake() as http:
            await look(http)
            async with http.get("/_control/looks") as response:
                logged = await response.json()
            await http.post("/_control/reset")
            async with http.get("/_control/looks") as response:
                after_reset = await response.json()

        assert logged == {
            "looks": [
                {
                    "for": "question",
                    "model": "gpt-6-luna",
                    "asked": "When does it leave?",
                    "picture_bytes": len(PICTURE),
                    "headers": {
                        "authorization": True,
                        "chatgpt-account-id": False,
                        "openai-alpha": None,
                    },
                }
            ]
        }
        assert after_reset == {"looks": []}

    @pytest.mark.parametrize(
        "change",
        [
            {"store": True},
            {"stream": False},
            {"input": []},
            {"text": {}},
            {"input": look_request(picture=b"GIF89a")["input"]},
        ],
        ids=["stored", "not streamed", "no picture", "no schema", "not a JPEG"],
    )
    async def test_should_reject_what_chatgpt_or_apollo_never_does(
        self, change: phones.Message
    ) -> None:
        async with (
            phones.running_fake() as http,
            http.post(
                http_adapter.LOOKS_PATH, json=look_request() | change
            ) as response,
        ):
            assert response.status == 400

    @pytest.mark.parametrize(
        "scripted",
        [
            {"text": "For what?"},
            {"for": "song"},
            {"for": "note", "delay": -1},
            {"for": "note", "refuse": {"as": "bored"}},
        ],
    )
    async def test_should_reject_a_look_it_cannot_follow(
        self, scripted: phones.Message
    ) -> None:
        async with phones.running_fake() as http:
            assert await queue(http, scripted) == 400
