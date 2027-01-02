from __future__ import annotations

import json

import httpx
import pytest

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.skydive import domain, http_adapter
from apollo_dev.voice import domain as voice_domain

COMMAND = {"type": "computer.click", "button": "left"}
PICTURE = {
    "at": 5.2,
    "width": 698,
    "height": 1568,
    "arrived_ntp_ms": 4_007_825_220_721,
    "taken_ntp_ms": None,
}
SESSION = {
    "id": "rtc_1",
    "state": "ended",
    "ended_by": "client_left",
    "headers": {"authorization": True},
    "platform": "windows",
    "session": {"type": "skydive"},
    "audio": {"seconds": 2, "speech_seconds": 1.5, "loudest_level": 0.25},
    "pictures": {
        "promised": {"width": 698, "height": 1568},
        "count": 1,
        "wrong_size": 0,
        "undated": 1,
        "out_of_order": 0,
        "latest": PICTURE,
    },
    "commands": [
        {"id": "cmd_1", "command": COMMAND, "status": "failed", "code": "blocked"},
        {"id": "cmd_2", "command": COMMAND, "status": None},
    ],
    "tools": [
        {
            "id": "call_1",
            "name": "read_screen",
            "arguments": {},
            "status": "succeeded",
            "output": "A button",
        }
    ],
    "received": [{"at": 1, "message": {"type": "audio_clear"}}],
    "sent": [],
}
ANSWERS: dict[tuple[str, str], dict[str, object]] = {
    ("POST", "/_control/skydive/queue"): {"queued": 1},
    ("POST", "/_control/skydive/cue"): {"session_id": "rtc_1"},
    ("POST", "/_control/reset"): {"status": "reset"},
    ("GET", "/_control/skydive/sessions"): {"sessions": [SESSION]},
}


class TestHttpFakeSkydiveClient:
    def test_should_call_control_endpoints_and_map_responses(self) -> None:
        sent: list[object] = []

        def handler(request: httpx.Request) -> httpx.Response:
            if request.content:
                sent.append(json.loads(request.content))
            if request.url.path.endswith("/rtc_1/pictures/latest.png"):
                return httpx.Response(200, content=b"latest PNG")
            if request.url.path.endswith("/rtc_1/pictures/first.png"):
                return httpx.Response(200, content=b"first PNG")
            answer = ANSWERS[(request.method, request.url.path)]
            return httpx.Response(200, json=answer)

        with httpx.Client(transport=httpx.MockTransport(handler)) as http_client:
            client = http_adapter.HttpFakeSkydiveClient("http://fake:1/", http_client)

            queued = client.queue_scripts(({"steps": []},))
            assert queued == voice_domain.QueueResult(1)
            assert client.cue() == domain.CueResult("rtc_1")
            assert client.reset() == voice_domain.ResetResult("reset")
            assert client.first_picture("rtc_1") == b"first PNG"
            assert client.latest_picture("rtc_1") == b"latest PNG"
            [session] = client.sessions()

        assert sent == [{"scripts": [{"steps": []}]}]
        assert session.pictures == domain.SeenPictures(
            promised=domain.Size(698, 1568),
            count=1,
            wrong_size=0,
            undated=1,
            out_of_order=0,
            latest=domain.Picture(5.2, 698, 1568, 4_007_825_220_721, None),
        )
        assert session.commands == (
            domain.Command("cmd_1", COMMAND, "failed", "blocked"),
            domain.Command("cmd_2", COMMAND, None),
        )
        assert session.tools == (
            domain.ToolCall("call_1", "read_screen", {}, "succeeded", "A button"),
        )
        assert session.received == (
            voice_domain.LoggedMessage(1, {"type": "audio_clear"}),
        )

    def test_should_show_why_a_script_was_rejected(self) -> None:
        answer = httpx.Response(400, json={"error": {"message": "Unknown 'do'"}})
        transport = httpx.MockTransport(lambda _: answer)
        with httpx.Client(transport=transport) as http_client:
            client = http_adapter.HttpFakeSkydiveClient("http://fake:1", http_client)

            with pytest.raises(fakes_domain.SchemaError, match="Unknown 'do'"):
                client.queue_scripts(({"steps": [{"do": "tap"}]},))
