from __future__ import annotations

import contextlib
import functools
import http
import http.server
import json
import signal
import threading
from typing import TYPE_CHECKING, Any, override

from apollo_dev.real_voice import domain, ssh_adapter

if TYPE_CHECKING:
    import socket
    from collections.abc import Callable, Generator, Mapping

_LOOPBACK = "127.0.0.1"
_OWN_NAMES = {_LOOPBACK, "localhost", "host.docker.internal"}
_IDLE_SECONDS = 5.0
_CONNECTION_HEADERS = {"host", "connection", "accept-encoding", "content-length"}
_PLUGIN_ONLY_HEADER = "originator"


class BridgeServer(http.server.ThreadingHTTPServer):
    daemon_threads = False

    def __init__(
        self, port: int, calls: domain.RealCalls, idle_seconds: float = _IDLE_SECONDS
    ) -> None:
        handler = functools.partial(_Handler, calls, idle_seconds)
        super().__init__((_LOOPBACK, port), handler)


class _Handler(http.server.BaseHTTPRequestHandler):
    def __init__(
        self,
        calls: domain.RealCalls,
        idle_seconds: float,
        request: socket.socket,
        client_address: tuple[str, int],
        server: BridgeServer,
    ) -> None:
        self._calls = calls
        request.settimeout(idle_seconds)
        super().__init__(request, client_address, server)

    def do_GET(self) -> None:
        if self._is_meant_for(ssh_adapter.ALLOWANCE_PATH):
            self._answer(lambda: self._calls.allowance(self._plugin_headers()))

    def do_POST(self) -> None:
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if not self._is_meant_for(ssh_adapter.CALL_PATH, ssh_adapter.LOOK_PATH):
            return
        if _PLUGIN_ONLY_HEADER not in self.headers:
            self._fail(
                http.HTTPStatus.BAD_REQUEST, f"{_PLUGIN_ONLY_HEADER} is missing."
            )
            return
        try:
            request = domain.PluginRequest(
                self._plugin_headers(), _as_httpx_sends(body)
            )
        except ValueError:
            self._fail(http.HTTPStatus.BAD_REQUEST, "The body is not JSON.")
            return
        ask = (
            self._calls.look
            if self.path == ssh_adapter.LOOK_PATH
            else self._calls.start
        )
        self._answer(lambda: ask(request))

    @override
    def log_message(self, format: str, *args: Any) -> None:
        pass

    def _is_meant_for(self, *paths: str) -> bool:
        if self.headers.get("Host", "").partition(":")[0].lower() not in _OWN_NAMES:
            self._fail(http.HTTPStatus.FORBIDDEN, "Unknown host name.")
            return False
        if self.path not in paths:
            self._fail(http.HTTPStatus.NOT_FOUND, "Unknown path.")
            return False
        return True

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


@contextlib.contextmanager
def serving_in_background(calls: domain.RealCalls) -> Generator[int]:
    try:
        with BridgeServer(0, calls) as server:
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                yield server.server_port
            finally:
                _ignore_stop_signals()
                server.shutdown()
                thread.join()
    finally:
        calls.hang_up_all()


def serve(
    calls: domain.RealCalls,
    port: int,
    *,
    announce: Callable[[int], None],
    idle_seconds: float = _IDLE_SECONDS,
) -> None:
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    with BridgeServer(port, calls, idle_seconds) as server:
        with contextlib.suppress(KeyboardInterrupt):
            announce(server.server_port)
            server.serve_forever()
        _ignore_stop_signals()
    calls.hang_up_all()


def _ignore_stop_signals() -> None:
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
