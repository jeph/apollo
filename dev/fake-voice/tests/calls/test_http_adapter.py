from __future__ import annotations

import time

import pytest

from apollo_fake_voice.calls import http_adapter
from tests.calls import call_client

RESETS_AT = 4_000_000_000


async def start(
    client: call_client.CallClient,
    headers: dict[str, str] | None = None,
) -> tuple[int, object]:
    async with client.http.post(
        http_adapter.CALLS_PATH,
        params=call_client.START_QUERY,
        json={"sdp": "v=0", "session": call_client.SESSION},
        headers=headers,
    ) as response:
        return response.status, await response.json()


class TestStart:
    async def test_should_answer_with_sdp_and_the_call_id(self) -> None:
        async with (
            call_client.client_at_fake() as client,
            await client.dial() as response,
        ):
            answer = await response.text()
            call = await client.inspect()

        assert response.status == 201
        assert response.content_type == "application/sdp"
        assert response.headers["Location"] == f"/v1/live/{call['id']}"
        assert answer.startswith("v=0\r\n")

    async def test_should_answer_as_late_as_the_script_says(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue({"steps": [], "answers_after": 0.3})
            dialed_at = time.monotonic()
            await client.dial()

        assert time.monotonic() - dialed_at >= 0.3

    async def test_should_refuse_once_as_used_up(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue(
                {
                    "refuse": {
                        "as": "used_up",
                        "resets_at": RESETS_AT,
                    }
                }
            )
            status, body = await start(client)
            call = await client.inspect()
            retried, _ = await start(client)

        assert status == 429
        assert call_client.field(body, "error", "type") == "usage_limit_reached"
        assert call_client.field(body, "error", "resets_at") == RESETS_AT
        assert (call["state"], call["ended_by"]) == ("refused", "used_up")
        assert retried == 400

    async def test_should_refuse_as_not_signed_in(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.queue({"refuse": {"as": "not_signed_in"}})
            status, body = await start(client)

        assert status == 401
        assert call_client.field(body, "error", "code") == "token_expired"

    async def test_should_show_that_a_sign_in_was_sent_but_never_its_value(
        self,
    ) -> None:
        headers = {
            "Authorization": "Bearer private",
            "ChatGPT-Account-Id": "private",
            "OpenAI-Alpha": "quicksilver=v2",
        }
        async with call_client.client_at_fake() as client:
            await client.queue({"refuse": {"as": "not_signed_in"}})
            await start(client, headers)
            call = await client.inspect()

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
            (call_client.START_QUERY, {"session": {}}),
            (call_client.START_QUERY, {"sdp": "v=0"}),
            (call_client.START_QUERY, {"sdp": "nonsense", "session": {}}),
            (call_client.START_QUERY, {"sdp": "v=0\r\nm=audio x\r\n", "session": {}}),
        ],
    )
    async def test_should_reject_a_malformed_start(
        self,
        query: dict[str, str],
        body: call_client.Message,
    ) -> None:
        async with (
            call_client.running_fake() as http,
            http.post(http_adapter.CALLS_PATH, params=query, json=body) as response,
        ):
            assert response.status == 400


class TestUsage:
    async def test_should_refuse_every_start_while_the_allowance_is_spent(
        self,
    ) -> None:
        async with call_client.client_at_fake() as client:
            spent = {"used_percent": 100, "resets_at": RESETS_AT}
            async with client.http.post("/_control/usage", json=spent) as response:
                usage = await response.json()
            statuses = [(await start(client))[0] for _ in range(2)]

        assert usage == spent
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
        script: call_client.Message,
    ) -> None:
        async with (
            call_client.running_fake() as http,
            http.post("/_control/queue", json={"scripts": [script]}) as response,
        ):
            assert response.status == 400

    async def test_should_forget_scripts_and_hang_up_on_reset(self) -> None:
        async with call_client.client_at_fake() as client:
            await client.call()
            await client.queue({"refuse": {"as": "not_signed_in"}})
            await client.http.post("/_control/reset")
            async with client.http.get("/_control/calls") as response:
                calls = await response.json()
            status, _ = await start(client)

        assert calls == {"calls": []}
        assert status == 400
