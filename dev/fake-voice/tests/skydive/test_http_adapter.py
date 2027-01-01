from __future__ import annotations

import pytest

from apollo_fake_voice.skydive import http_adapter
from tests.calls import call_client
from tests.skydive import pilot_client

RESETS_AT = 4_000_000_000


def changed(part: str, **fields: object) -> pilot_client.Message:
    body = pilot_client.offer("v=0")
    source = body[part]
    assert isinstance(source, dict)
    return {**body, part: {**source, **fields}}


async def start(client: pilot_client.PilotClient) -> tuple[int, object]:
    async with await client.post(pilot_client.offer("v=0")) as response:
        return response.status, await response.json()


class TestStart:
    async def test_should_repeat_the_session_with_its_id_in_the_answer(self) -> None:
        async with (
            pilot_client.client_at_fake() as client,
            await client.dial() as response,
        ):
            body = await response.json()
            async with client.http.get("/_control/skydive/sessions") as sessions:
                [session] = (await sessions.json())["sessions"]

        assert response.status == 201
        assert body["session"] == {**pilot_client.SESSION, "id": session["id"]}
        assert body["transport"]["type"] == "webrtc"
        assert body["transport"]["sdp"].startswith("v=0\r\n")

    async def test_should_show_the_request_but_never_the_sign_in(self) -> None:
        headers = {"Authorization": "Bearer private", "ChatGPT-Account-Id": "private"}
        async with pilot_client.client_at_fake() as client:
            await client.http.post("/_control/usage", json={"used_percent": 100})
            await client.http.post(
                http_adapter.SESSIONS_PATH,
                json=pilot_client.offer("v=0"),
                headers=headers,
            )
            async with client.http.get("/_control/skydive/sessions") as response:
                [session] = (await response.json())["sessions"]

        assert session["platform"] == "windows"
        assert session["session"] == pilot_client.SESSION
        assert session["headers"] == {
            "authorization": True,
            "chatgpt-account-id": True,
            "openai-alpha": None,
        }

    @pytest.mark.parametrize(
        ("body", "problem"),
        [
            (changed("session", type="realtime"), "'type' must be 'skydive'"),
            (changed("session", context="Hello."), "size of the pictures"),
            (
                changed("session", context="Screen: 64x64. " + "é" * 16_384),
                "at most 32768 bytes",
            ),
            (
                changed("session", computer={"platform": "android"}),
                "['macos', 'windows']",
            ),
            (changed("transport", dcid=None), "'dcid' must be 0"),
            (changed("transport", sdp=""), "'sdp' must be"),
            (pilot_client.offer("hello"), "SDP offer"),
        ],
        ids=["type", "size", "length", "platform", "channel", "no SDP", "bad SDP"],
    )
    async def test_should_say_what_is_wrong_with_a_request(
        self, body: pilot_client.Message, problem: str
    ) -> None:
        async with (
            pilot_client.client_at_fake() as client,
            await client.post(body) as response,
        ):
            answer = await response.json()

        assert response.status == 400
        assert problem in answer["error"]["message"]

    async def test_should_take_no_video_but_h264(self) -> None:
        async with (
            pilot_client.client_at_fake(codec="video/VP8") as client,
            await client.dial() as response,
        ):
            answer = await response.json()

        assert response.status == 400
        assert "audio, video" in answer["error"]["message"]


class TestRefusal:
    async def test_should_refuse_once_as_not_signed_in(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.http.post(
                "/_control/skydive/queue",
                json={"scripts": [{"refuse": {"as": "not_signed_in"}}]},
            )
            status, body = await start(client)
            async with client.http.get("/_control/skydive/sessions") as response:
                [session] = (await response.json())["sessions"]
            retried, _ = await start(client)

        assert status == 401
        assert call_client.field(body, "error", "code") == "token_expired"
        assert (session["state"], session["ended_by"]) == ("refused", "not_signed_in")
        assert retried == 400

    async def test_should_refuse_once_as_used_up(self) -> None:
        refusal = {"as": "used_up", "resets_at": RESETS_AT}
        async with pilot_client.client_at_fake() as client:
            await client.http.post(
                "/_control/skydive/queue", json={"scripts": [{"refuse": refusal}]}
            )
            status, body = await start(client)
            retried, _ = await start(client)

        assert status == 429
        assert call_client.field(body, "error", "type") == "usage_limit_reached"
        assert call_client.field(body, "error", "resets_at") == RESETS_AT
        assert retried == 400

    async def test_should_share_the_allowance_with_live(self) -> None:
        async with pilot_client.client_at_fake() as client:
            await client.http.post(
                "/_control/usage", json={"used_percent": 100, "resets_at": RESETS_AT}
            )
            used_up = [await start(client) for _ in range(2)]
            await client.http.post("/_control/reset")
            status, _ = await start(client)

        assert [status for status, _ in used_up] == [429, 429]
        assert call_client.field(used_up[0][1], "error", "resets_at") == RESETS_AT
        assert status == 400
