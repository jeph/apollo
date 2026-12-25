from __future__ import annotations

import asyncio
import contextlib
import http.server
import json
import threading
from typing import TYPE_CHECKING, Any, override

import pytest

from apollo_dev.voice_cases import telling_adapter

if TYPE_CHECKING:
    from collections.abc import Generator


class _FastModel(http.server.HTTPServer):
    def __init__(self, status: int) -> None:
        super().__init__(("127.0.0.1", 0), _Handler)
        self.status = status
        self.asked: list[object] = []


class _Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        assert isinstance(self.server, _FastModel)
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.asked.append(json.loads(body["input"][0]["content"][0]["text"]))
        verdict = json.dumps({"missing": [], "told": True})
        self.send_response(self.server.status)
        self.end_headers()
        for event in (
            {"type": "response.output_text.delta", "delta": verdict},
            {"type": "response.completed"},
        ):
            self.wfile.write(f"data: {json.dumps(event)}\n\n".encode())

    @override
    def log_message(self, format: str, *args: Any) -> None:
        pass


@contextlib.contextmanager
def _fast_model(status: int) -> Generator[tuple[_FastModel, str]]:
    with _FastModel(status) as server:
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        yield server, f"http://127.0.0.1:{server.server_port}"
        server.shutdown()
        thread.join()


class TestPluginJudge:
    @pytest.mark.parametrize(("status", "verdict"), [(200, True), (429, None)])
    def test_should_ask_as_the_plugin_does_and_not_decide_after_a_refusal(
        self, *, status: int, verdict: bool | None
    ) -> None:
        line = {"speaker": "voice", "text": "At eight—", "is_cut_off": True}
        telling: dict[str, object] = {
            "text": "At 8:15.",
            "is_summary": False,
            "said": [line],
        }

        with _fast_model(status) as (server, url):
            told = asyncio.run(telling_adapter.PluginJudge(url).was_told(telling))

        assert told is verdict
        assert server.asked == [
            {
                "result": "At 8:15.",
                "said": [{"who": "assistant", "text": "At eight—", "cut_off": True}],
            }
        ]
