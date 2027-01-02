"""A web page that tells what was done to it, for scenes that use the device.

`uiautomator` would do that too, but it switches mobile control off each time.
"""

from __future__ import annotations

import http
import http.server
import importlib.resources
import json
import threading
from typing import TYPE_CHECKING, Any, Self, override

if TYPE_CHECKING:
    import types
    from collections.abc import Mapping

type Report = Mapping[str, Any]

_HOST_SEEN_FROM_EMULATOR = "10.0.2.2"
_REPORTS = "/reports"


class PracticePage:
    def __init__(self) -> None:
        self._reports: list[Report] = []
        self._server = http.server.ThreadingHTTPServer(
            ("127.0.0.1", 0), _handler(self._reports)
        )

    def __enter__(self) -> Self:
        threading.Thread(target=self._server.serve_forever, daemon=True).start()
        return self

    def __exit__(
        self,
        kind: type[BaseException] | None,
        error: BaseException | None,
        trace: types.TracebackType | None,
    ) -> None:
        self._server.shutdown()
        self._server.server_close()

    @property
    def port(self) -> int:
        return self._server.server_port

    @property
    def url(self) -> str:
        return f"http://{_HOST_SEEN_FROM_EMULATOR}:{self.port}"

    def reports(self) -> tuple[Report, ...]:
        return tuple(self._reports)

    def forget(self) -> None:
        self._reports.clear()


def _handler(reports: list[Report]) -> type[http.server.BaseHTTPRequestHandler]:
    page = importlib.resources.files(__package__).joinpath("practice_page.html")
    content = page.read_bytes()

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            self._answer(content)

        def do_POST(self) -> None:
            if self.path != _REPORTS:
                self.send_error(http.HTTPStatus.NOT_FOUND)
                return
            length = int(self.headers["Content-Length"])
            reports.append(json.loads(self.rfile.read(length)))
            self._answer(b"")

        @override
        def log_message(self, format: str, *args: object) -> None:
            pass

        def _answer(self, body: bytes) -> None:
            self.send_response(http.HTTPStatus.OK)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    return Handler
