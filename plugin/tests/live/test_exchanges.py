from __future__ import annotations

import asyncio
import contextlib
import http.server
import json
import sys
import threading
import types
from typing import TYPE_CHECKING, Any

import pytest

from apollo_plugin import config as plugin_config
from apollo_plugin.live import (
    calls,
    chatgpt_calls,
    development_exchange,
    domain,
    signed_in_exchange,
)

if TYPE_CHECKING:
    from collections.abc import Iterator

_NOW_MS = 1_797_000_000_000
_CALL_PATH = "/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas"
_HEADERS = {
    "OpenAI-Alpha": "quicksilver=v2",
    "User-Agent": "HermesAgent/1.0.6",
    "originator": "hermes-agent",
}
_SIGN_IN = "synthetic-sign-in"
_REQUEST = {"sdp": "v=0 private-offer", "session": {"model": "gpt-live"}}


class _NotSignedInError(RuntimeError):
    pass


class _HttpError(Exception):
    pass


class _AuthError(RuntimeError):
    def __init__(self, code: str, retry_after: float | None = None) -> None:
        super().__init__(f"auth failed for {_SIGN_IN}")
        self.code = code
        self.retry_after = retry_after


@pytest.fixture(autouse=True)
def hermes_modules(monkeypatch: pytest.MonkeyPatch) -> None:
    for name, attributes in {
        "hermes_cli.plugin_provider_requests": {
            "ProviderNotSignedIn": _NotSignedInError
        },
        "httpx": {"HTTPError": _HttpError},
    }.items():
        module = types.ModuleType(name)
        vars(module).update(attributes)
        monkeypatch.setitem(sys.modules, name, module)


class _Hermes:
    def __init__(self, outcome: object) -> None:
        self._outcome = outcome
        self.requests: list[tuple[tuple[object, ...], dict[str, Any]]] = []

    def request_signed_in(self, *args: object, **kwargs: object) -> object:
        self.requests.append((args, kwargs))
        if isinstance(self._outcome, Exception):
            raise self._outcome
        return self._outcome


def _signed_in(hermes: _Hermes) -> signed_in_exchange.SignedInExchange:
    return signed_in_exchange.SignedInExchange(
        hermes.request_signed_in, headers=_HEADERS, now_ms=lambda: _NOW_MS
    )


class TestSignedInExchange:
    def test_should_let_hermes_send_the_request_to_chatgpt(self) -> None:
        hermes = _Hermes(
            types.SimpleNamespace(
                status=201, headers={"location": "/v1/live/rtc_1"}, body=b"v=0"
            )
        )

        reply = _signed_in(hermes).post(_REQUEST)

        assert reply == chatgpt_calls.Reply(201, "/v1/live/rtc_1", b"v=0")
        assert hermes.requests == [
            (
                (
                    "openai-codex",
                    "POST",
                    f"https://chatgpt.com{_CALL_PATH}",
                ),
                {
                    "json": _REQUEST,
                    "headers": _HEADERS,
                    "timeout": 20.0,
                },
            )
        ]

    @pytest.mark.parametrize(
        ("failure", "expected"),
        [
            (_NotSignedInError(_SIGN_IN), domain.NotSignedInError),
            (_AuthError("codex_refresh_failed"), domain.UnavailableError),
            (PermissionError(_SIGN_IN), domain.UnavailableError),
            (_HttpError(_SIGN_IN), domain.UnavailableError),
            (TimeoutError(_SIGN_IN), domain.UnavailableError),
        ],
        ids=["no login", "refresh failed", "not allowed", "network", "lock timeout"],
    )
    def test_should_translate_hermes_failures_without_their_text(
        self,
        failure: Exception,
        expected: type[domain.LiveError],
        caplog: pytest.LogCaptureFixture,
    ) -> None:
        with caplog.at_level("DEBUG"), pytest.raises(domain.LiveError) as raised:
            _signed_in(_Hermes(failure)).post(_REQUEST)

        assert type(raised.value) is expected
        assert raised.value.__cause__ is None
        assert _SIGN_IN not in f"{caplog.text}{raised.value!r}"
        assert "private-offer" not in caplog.text

    def test_should_say_when_the_plan_is_back_if_hermes_already_knows(self) -> None:
        hermes = _Hermes(_AuthError("codex_rate_limited", retry_after=60))

        with pytest.raises(domain.UsedUpError) as raised:
            _signed_in(hermes).post(_REQUEST)

        assert raised.value.resets_at_ms == _NOW_MS + 60_000

    def test_should_refuse_a_used_up_plan_without_a_known_reset(self) -> None:
        hermes = _Hermes(_AuthError("codex_rate_limited"))

        with pytest.raises(domain.RefusedError) as raised:
            _signed_in(hermes).post(_REQUEST)

        assert "used up" in raised.value.message


class _Server(http.server.ThreadingHTTPServer):
    reply_status = 201
    reply_body = b"v=0 answer"
    received: tuple[str, dict[str, str], bytes] | None = None


class _Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        server = self.server
        assert isinstance(server, _Server)
        body = self.rfile.read(int(self.headers["Content-Length"]))
        server.received = (
            self.path,
            {name.lower(): value for name, value in self.headers.items()},
            body,
        )
        self.send_response(server.reply_status)
        self.send_header("Location", "/v1/live/rtc_dev")
        self.send_header("Content-Length", str(len(server.reply_body)))
        self.end_headers()
        with contextlib.suppress(OSError):
            self.wfile.write(server.reply_body)

    def log_request(self, code: int | str = "-", size: int | str = "-") -> None:
        pass


@pytest.fixture
def server() -> Iterator[_Server]:
    with _Server(("127.0.0.1", 0), _Handler) as running:
        thread = threading.Thread(target=running.serve_forever)
        thread.start()
        yield running
        running.shutdown()
        thread.join()


def _development(port: int) -> development_exchange.DevelopmentExchange:
    return development_exchange.DevelopmentExchange(
        plugin_config.LiveDevAddress("127.0.0.1", port), headers=_HEADERS
    )


class TestDevelopmentExchange:
    def test_should_send_the_same_request_without_a_sign_in(
        self, server: _Server
    ) -> None:
        reply = _development(server.server_port).post(_REQUEST)

        assert reply == chatgpt_calls.Reply(201, "/v1/live/rtc_dev", b"v=0 answer")
        assert server.received is not None
        path, headers, body = server.received
        assert path == _CALL_PATH
        assert json.loads(body) == _REQUEST
        assert {name: headers[name.lower()] for name in _HEADERS} == _HEADERS
        assert not {"authorization", "cookie", "chatgpt-account-id"} & headers.keys()

    def test_should_not_read_an_endless_answer(self, server: _Server) -> None:
        server.reply_body = b"a" * (chatgpt_calls.MAX_REPLY_BYTES * 2)

        reply = _development(server.server_port).post(_REQUEST)

        assert len(reply.body) == chatgpt_calls.MAX_REPLY_BYTES + 1

    def test_should_say_live_is_unavailable_when_nothing_listens(self) -> None:
        with _Server(("127.0.0.1", 0), _Handler) as stopped:
            port = stopped.server_port

        with pytest.raises(domain.UnavailableError):
            _development(port).post(_REQUEST)


class TestChoosingWhereCallsStart:
    def test_should_never_use_the_sign_in_with_a_development_address(
        self, server: _Server
    ) -> None:
        hermes = _Hermes(_NotSignedInError())
        starter = calls.build_calls(
            dev_address=plugin_config.LiveDevAddress("127.0.0.1", server.server_port),
            request_signed_in=hermes.request_signed_in,
            hermes_version="1.0.6",
            get_setting={"live_model": "gpt-live-next"}.get,
            now_ms=lambda: _NOW_MS,
        )
        assert starter is not None

        call = asyncio.run(starter.start(domain.Offer("trip", sdp="v=0")))

        assert call == domain.Call("rtc_dev", "v=0 answer")
        assert hermes.requests == []
        assert server.received is not None
        assert server.received[1]["user-agent"] == _HEADERS["User-Agent"]
        assert json.loads(server.received[2])["session"]["model"] == "gpt-live-next"

    def test_should_not_offer_calls_when_hermes_cannot_attach_a_sign_in(self) -> None:
        starter = calls.build_calls(
            dev_address=None,
            request_signed_in=None,
            hermes_version="1.0.6",
            get_setting={}.get,
            now_ms=lambda: _NOW_MS,
        )

        assert starter is None
