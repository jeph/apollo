from __future__ import annotations

import time

import pytest

from apollo_fake_voice.calls import http_adapter
from tests.calls import phone as phones

RESETS_AT = 4_000_000_000


async def start(
    phone: phones.Phone,
    headers: dict[str, str] | None = None,
) -> tuple[int, object]:
    async with phone.http.post(
        http_adapter.CALLS_PATH,
        params=phones.START_QUERY,
        json={"sdp": "v=0", "session": phones.SESSION},
        headers=headers,
    ) as response:
        return response.status, await response.json()


class TestStart:
    async def test_should_answer_with_sdp_and_the_call_id(self) -> None:
        async with phones.phone_at_fake() as phone, await phone.dial() as response:
            answer = await response.text()
            call = await phone.inspect()

        assert response.status == 201
        assert response.content_type == "application/sdp"
        assert response.headers["Location"] == f"/v1/live/{call['id']}"
        assert answer.startswith("v=0\r\n")

    async def test_should_answer_as_late_as_the_script_says(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue({"steps": [], "answers_after": 0.3})
            dialed_at = time.monotonic()
            await phone.dial()

        assert time.monotonic() - dialed_at >= 0.3

    async def test_should_refuse_once_as_used_up(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue(
                {
                    "refuse": {
                        "as": "used_up",
                        "resets_at": RESETS_AT,
                        "voice_limit_message": "Voice is back tomorrow.",
                    }
                }
            )
            status, body = await start(phone)
            call = await phone.inspect()
            retried, _ = await start(phone)

        assert status == 429
        assert phones.field(body, "error", "type") == "usage_limit_reached"
        assert phones.field(body, "error", "resets_at") == RESETS_AT
        assert (
            phones.field(body, "voice_limit_message", "description")
            == "Voice is back tomorrow."
        )
        assert (call["state"], call["ended_by"]) == ("refused", "used_up")
        assert retried == 400

    async def test_should_refuse_as_not_signed_in(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.queue({"refuse": {"as": "not_signed_in"}})
            status, body = await start(phone)

        assert status == 401
        assert phones.field(body, "error", "code") == "token_expired"

    async def test_should_show_that_a_sign_in_was_sent_but_never_its_value(
        self,
    ) -> None:
        headers = {
            "Authorization": "Bearer private",
            "ChatGPT-Account-Id": "private",
            "OpenAI-Alpha": "quicksilver=v2",
        }
        async with phones.phone_at_fake() as phone:
            await phone.queue({"refuse": {"as": "not_signed_in"}})
            await start(phone, headers)
            call = await phone.inspect()

        assert call["headers"] == {
            "authorization": True,
            "chatgpt-account-id": True,
            "openai-alpha": "quicksilver=v2",
        }
        assert "private" not in str(call)

    @pytest.mark.parametrize(
        ("query", "body"),
        [
            ({}, {"sdp": "v=0", "session": {}}),
            (phones.START_QUERY, {"session": {}}),
            (phones.START_QUERY, {"sdp": "v=0"}),
            (phones.START_QUERY, {"sdp": "nonsense", "session": {}}),
            (phones.START_QUERY, {"sdp": "v=0\r\nm=audio x\r\n", "session": {}}),
        ],
    )
    async def test_should_reject_a_malformed_start(
        self,
        query: dict[str, str],
        body: phones.Message,
    ) -> None:
        async with (
            phones.running_fake() as http,
            http.post(http_adapter.CALLS_PATH, params=query, json=body) as response,
        ):
            assert response.status == 400


class TestUsage:
    async def test_should_refuse_every_start_while_the_allowance_is_spent(
        self,
    ) -> None:
        async with phones.phone_at_fake() as phone:
            spent = {"used_percent": 100, "resets_at": RESETS_AT}
            await phone.http.post("/_control/usage", json=spent)
            async with phone.http.get(http_adapter.USAGE_PATH) as response:
                usage = await response.json()
            statuses = [(await start(phone))[0] for _ in range(2)]

        assert phones.field(usage, "rate_limit", "limit_reached") is True
        assert phones.field(usage, "rate_limit", "primary_window", "reset_at") == (
            RESETS_AT
        )
        assert statuses == [429, 429]


class TestControl:
    @pytest.mark.parametrize(
        "script",
        [
            {"steps": [{"do": "dance"}]},
            {"steps": [{"do": "wait", "minutes": 1}]},
            {"steps": [{"do": "hand_over"}]},
            {"steps": [{"do": "say", "text": " "}]},
            {"steps": [], "hears": ["Both"]},
            {"results": [{"do": "cut_off", "after_words": 0}]},
            {"stepz": []},
        ],
    )
    async def test_should_reject_a_script_it_cannot_follow(
        self,
        script: phones.Message,
    ) -> None:
        async with (
            phones.running_fake() as http,
            http.post("/_control/queue", json={"scripts": [script]}) as response,
        ):
            assert response.status == 400

    async def test_should_forget_scripts_and_hang_up_on_reset(self) -> None:
        async with phones.phone_at_fake() as phone:
            await phone.call()
            await phone.queue({"refuse": {"as": "not_signed_in"}})
            await phone.http.post("/_control/reset")
            async with phone.http.get("/_control/calls") as response:
                calls = await response.json()
            status, _ = await start(phone)

        assert calls == {"calls": []}
        assert status == 400
