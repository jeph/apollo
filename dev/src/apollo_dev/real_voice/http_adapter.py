from __future__ import annotations

import contextlib
import functools
import http
import http.server
import json
import signal
import threading
import time
from typing import TYPE_CHECKING, Any, override

from apollo_dev.real_voice import domain, schemas, ssh_adapter

if TYPE_CHECKING:
    import socket
    from collections.abc import Callable, Mapping

_LOOPBACK = "127.0.0.1"
_CONNECTION_HEADERS = {"host", "connection", "accept-encoding", "content-length"}
_PLUGIN_ONLY_HEADER = "OpenAI-Alpha"


class BridgeServer(http.server.ThreadingHTTPServer):
    daemon_threads = False

    def __init__(self, port: int, calls: domain.RealCalls) -> None:
        super().__init__((_LOOPBACK, port), functools.partial(_Handler, calls))


class _Handler(http.server.BaseHTTPRequestHandler):
    def __init__(
        self,
        calls: domain.RealCalls,
        request: socket.socket,
        client_address: tuple[str, int],
        server: BridgeServer,
    ) -> None:
        self._calls = calls
        super().__init__(request, client_address, server)

    def do_GET(self) -> None:
        if self.path != ssh_adapter.ALLOWANCE_PATH:
            self._fail(http.HTTPStatus.NOT_FOUND, "Unknown path.")
            return
        self._answer(lambda: self._calls.allowance(self._plugin_headers()))

    def do_POST(self) -> None:
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if self.path != ssh_adapter.CALL_PATH:
            self._fail(http.HTTPStatus.NOT_FOUND, "Unknown path.")
            return
        if _PLUGIN_ONLY_HEADER not in self.headers:
            self._fail(
                http.HTTPStatus.BAD_REQUEST, f"{_PLUGIN_ONLY_HEADER} is missing."
            )
            return
        try:
            request = domain.StartRequest(self._plugin_headers(), _as_httpx_sends(body))
        except ValueError:
            self._fail(http.HTTPStatus.BAD_REQUEST, "The body is not JSON.")
            return
        self._answer(lambda: self._calls.start(request))

    @override
    def log_message(self, format: str, *args: Any) -> None:
        pass

    def _plugin_headers(self) -> Mapping[str, str]:
        return {
            name: value
            for name, value in self.headers.items()
            if name.lower() not in _CONNECTION_HEADERS
        }

    def _answer(self, ask: Callable[[], domain.Reply | domain.UsedShare]) -> None:
        try:
            answer = ask()
        except domain.NotSignedInError as error:
            self._fail(http.HTTPStatus.UNAUTHORIZED, str(error))
        except domain.LoginHostError as error:
            self._fail(http.HTTPStatus.SERVICE_UNAVAILABLE, str(error))
        else:
            if isinstance(answer, domain.UsedShare):
                answer = _limit_reached(answer)
            self._send(answer)

    def _fail(self, status: http.HTTPStatus, message: str) -> None:
        self._send(_json_reply(status, {"error": {"message": message}}))

    def _send(self, reply: domain.Reply) -> None:
        self.send_response(reply.status)
        self.send_header("Content-Type", reply.content_type)
        self.send_header("Content-Length", str(len(reply.body)))
        if reply.location is not None:
            self.send_header("Location", reply.location)
        self.end_headers()
        self.wfile.write(reply.body)


def _as_httpx_sends(body: bytes) -> bytes:
    payload = json.loads(body)
    return json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode()


def _limit_reached(used: domain.UsedShare) -> domain.Reply:
    return _json_reply(
        http.HTTPStatus.TOO_MANY_REQUESTS,
        {
            "error": {
                "type": "usage_limit_reached",
                "message": "The limit of apollo-dev is reached",
                "resets_at": used.resets_at,
            },
            "voice_limit_message": {
                "description": f"{used.percent}% of the allowance is used, "
                "and test calls stop there."
            },
        },
    )


def _json_reply(status: http.HTTPStatus, payload: object) -> domain.Reply:
    return domain.Reply(status, "application/json", json.dumps(payload).encode())


def serve(
    chatgpt: domain.ChatGpt,
    limits: domain.Limits,
    port: int,
    *,
    announce: Callable[[int], None],
    report: Callable[[str], None],
) -> None:
    calls = domain.RealCalls(
        chatgpt,
        limits,
        read_used_share=schemas.read_used_share,
        call_later=_call_later,
        report=lambda line: report(f"{time.strftime('%H:%M:%S')} {line}"),
    )
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    with BridgeServer(port, calls) as server:
        announce(server.server_port)
        with contextlib.suppress(KeyboardInterrupt):
            server.serve_forever()
        signal.signal(signal.SIGINT, signal.SIG_IGN)
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
    calls.hang_up_all()


def _call_later(seconds: float, run: Callable[[], None]) -> threading.Timer:
    timer = threading.Timer(seconds, run)
    timer.start()
    return timer
