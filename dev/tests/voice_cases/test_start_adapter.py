from __future__ import annotations

import asyncio
import contextlib
import http.server
import json
import threading
from typing import TYPE_CHECKING, Any, override

import pytest
from apollo_plugin.live import chatgpt_calls, voice_prompt
from apollo_plugin.live import domain as live_domain

from apollo_dev.voice_cases import domain, performance, start_adapter

if TYPE_CHECKING:
    from collections.abc import Generator


class _Voice(http.server.HTTPServer):
    def __init__(self, status: int) -> None:
        super().__init__(("127.0.0.1", 0), _Handler)
        self.status = status
        self.sessions: list[object] = []


class _Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        assert isinstance(self.server, _Voice)
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.sessions.append(body["session"])
        self.send_response(self.server.status)
        self.send_header("Location", "/v1/live/rtc_1")
        self.end_headers()
        self.wfile.write(f"v=0 answer to {body['sdp']}".encode())

    @override
    def log_message(self, format: str, *args: Any) -> None:
        pass


@contextlib.contextmanager
def _voice(status: int) -> Generator[tuple[_Voice, str]]:
    with _Voice(status) as server:
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        yield server, f"http://127.0.0.1:{server.server_port}"
        server.shutdown()
        thread.join()


def _session(instructions: str, model: str, voice: str) -> dict[str, object]:
    return {
        "model": model,
        "instructions": instructions,
        "audio": {"output": {"voice": voice}},
        "delegation": {"type": "client"},
        "initial_items": [
            {
                "type": "message",
                "role": "developer",
                "content": [{"type": "input_text", "text": instructions}],
            }
        ],
    }


class TestPluginStart:
    def test_should_begin_with_what_was_written_before(self) -> None:
        history = [domain.Written("user", "Hallo 👋", 2)]
        with _voice(201) as (server, url):
            start = start_adapter.PluginStart(url, start_adapter.VoiceSetup())
            asyncio.run(start.start("offer", history))

        (session,) = server.sessions
        assert isinstance(session, dict)
        assert [
            item["content"][0]["text"]
            for item in session["initial_items"]
            if item["role"] == "user"
        ] == ["Hallo 👋", "Hallo 👋"]

    def test_should_start_calls_as_the_plugin_does_unless_told_otherwise(self) -> None:
        changed = start_adapter.VoiceSetup('Say "hi".\n', "other-model", "ember")
        with _voice(201) as (server, url):
            answers = [
                asyncio.run(start_adapter.PluginStart(url, setup).start("offer"))
                for setup in (start_adapter.VoiceSetup(), changed)
            ]

        assert answers == [live_domain.Call("rtc_1", "v=0 answer to offer")] * 2
        assert server.sessions == [
            _session(
                voice_prompt.instructions(
                    agent_name=live_domain.DEFAULT_AGENT_NAME,
                    language=start_adapter.LANGUAGE,
                    time_zone=start_adapter.TIME_ZONE,
                    voice_instructions=None,
                ),
                chatgpt_calls.DEFAULT_MODEL,
                chatgpt_calls.DEFAULT_VOICE,
            ),
            _session('Say "hi".\n', "other-model", "ember"),
        ]

    def test_should_say_that_the_call_was_refused(self) -> None:
        with (
            _voice(400) as (_, url),
            pytest.raises(performance.CallFailedError, match="refused"),
        ):
            asyncio.run(
                start_adapter.PluginStart(url, start_adapter.VoiceSetup()).start("o")
            )
