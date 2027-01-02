from __future__ import annotations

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
    chatgpt_exchange,
    composition,
    development_exchange,
    domain,
    signed_in_exchange,
)
from apollo_plugin.shared import device_platform

if TYPE_CHECKING:
    from collections.abc import Callable, Iterator, Mapping

_NOW_MS = 1_797_000_000_000
_CALL_PATH = "/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas"
_CHECK_PATH = "/backend-api/codex/responses"
_PILOT_OFFER = domain.PilotOffer(
    sdp="v=0",
    platform=device_platform.DevicePlatform.ANDROID,
    width=720,
    height=1600,
    language="en-US",
    agent_name="Apollo",
)
_IDENTITY = {"User-Agent": "HermesAgent/1.0.6", "originator": "hermes-agent"}
_ROUTE = chatgpt_exchange.Route(
    path="/backend-api/some/route?with=query",
    timeout_seconds=7.0,
    max_reply_bytes=1000,
    headers={"Accept": "text/event-stream"},
)
_HEADERS = {**_IDENTITY, "Accept": "text/event-stream"}
_SIGN_IN = "synthetic-sign-in"
_REQUEST = {"sdp": "v=0 private-offer", "session": {"model": "gpt-live"}}
_TELLING = domain.Telling("The train leaves at 9:39.", ())


class _NotSignedInError(RuntimeError):
    pass


class _HttpError(Exception):
    pass


class _AuthError(RuntimeError):
    def __init__(
        self,
        code: str,
        retry_after: float | None = None,
        *,
        relogin_required: bool = False,
    ) -> None:
        super().__init__(f"auth failed for {_SIGN_IN}")
        self.relogin_required = relogin_required
        self.code = code
        self.retry_after = retry_after


@pytest.fixture(autouse=True)
def hermes_modules(monkeypatch: pytest.MonkeyPatch) -> None:
    for name, attributes in {
        "hermes_cli.plugin_provider_requests": {
            "ProviderNotSignedIn": _NotSignedInError
        },
        "hermes_cli.config": {"load_config_readonly": dict},
        "hermes_time": {"get_timezone": lambda: None},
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
        hermes.request_signed_in, headers=_IDENTITY, now_ms=lambda: _NOW_MS
    )


class TestSignedInExchange:
    def test_should_let_hermes_send_the_request_to_chatgpt(self) -> None:
        hermes = _Hermes(
            types.SimpleNamespace(
                status=201, headers={"location": "/v1/live/rtc_1"}, body=b"v=0"
            )
        )

        reply = _signed_in(hermes).post(_ROUTE, _REQUEST)

        assert reply == chatgpt_exchange.Reply(201, "/v1/live/rtc_1", b"v=0")
        assert hermes.requests == [
            (
                (
                    "openai-codex",
                    "POST",
                    "https://chatgpt.com/backend-api/some/route?with=query",
                ),
                {
                    "json": _REQUEST,
                    "headers": _HEADERS,
                    "timeout": 7.0,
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
            _signed_in(_Hermes(failure)).post(_ROUTE, _REQUEST)

        assert type(raised.value) is expected
        assert raised.value.__cause__ is None
        assert _SIGN_IN not in f"{caplog.text}{raised.value!r}"
        assert "private-offer" not in caplog.text

    def test_should_say_when_the_plan_is_back_if_hermes_already_knows(self) -> None:
        hermes = _Hermes(_AuthError("codex_rate_limited", retry_after=60))

        with pytest.raises(domain.UsedUpError) as raised:
            _signed_in(hermes).post(_ROUTE, _REQUEST)

        assert raised.value.resets_at_ms == _NOW_MS + 60_000

    def test_should_not_call_the_plan_used_up_when_renewing_may_be_limited(
        self,
    ) -> None:
        hermes = _Hermes(_AuthError("codex_rate_limited"))

        with pytest.raises(domain.RefusedError) as raised:
            _signed_in(hermes).post(_ROUTE, _REQUEST)

        assert raised.value.message == (
            "ChatGPT is limiting calls right now. Try again later."
        )


class TestSignInCheck:
    @pytest.mark.parametrize(
        ("outcome", "expected"),
        [
            ({"api_key": _SIGN_IN}, True),
            (_AuthError("codex_auth_missing", relogin_required=True), False),
            (_AuthError("codex_rate_limited"), True),
            (_AuthError("codex_refresh_failed"), None),
            (OSError(_SIGN_IN), None),
        ],
        ids=["signed in", "no login", "used up", "unclear", "unreadable"],
    )
    def test_should_read_the_sign_in_without_changing_or_repeating_it(
        self,
        outcome: object,
        monkeypatch: pytest.MonkeyPatch,
        caplog: pytest.LogCaptureFixture,
        *,
        expected: bool | None,
    ) -> None:
        hermes = _Hermes(outcome)
        module = types.ModuleType("hermes_cli.auth_codex")
        vars(module).update(resolve_codex_runtime_credentials=hermes.request_signed_in)
        monkeypatch.setitem(sys.modules, module.__name__, module)

        with caplog.at_level("DEBUG"):
            is_signed_in = _signed_in(hermes).is_signed_in()

        assert is_signed_in is expected
        assert hermes.requests == [((), {"read_only": True})]
        assert _SIGN_IN not in caplog.text


class _Server(http.server.ThreadingHTTPServer):
    reply_status = 201
    reply_body = b"v=0 answer"
    received: tuple[str, dict[str, str], bytes] | None = None

    def __init__(self) -> None:
        super().__init__(("127.0.0.1", 0), _Handler)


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
    with _Server() as running:
        thread = threading.Thread(target=running.serve_forever)
        thread.start()
        yield running
        running.shutdown()
        thread.join()


def _development(port: int) -> development_exchange.DevelopmentExchange:
    return development_exchange.DevelopmentExchange(
        plugin_config.LiveDevAddress("127.0.0.1", port), headers=_IDENTITY
    )


class TestDevelopmentExchange:
    def test_should_send_the_same_request_without_a_sign_in(
        self, server: _Server
    ) -> None:
        reply = _development(server.server_port).post(_ROUTE, _REQUEST)

        assert reply == chatgpt_exchange.Reply(201, "/v1/live/rtc_dev", b"v=0 answer")
        assert server.received is not None
        path, headers, body = server.received
        assert path == _ROUTE.path
        assert json.loads(body) == _REQUEST
        assert {name: headers[name.lower()] for name in _HEADERS} == _HEADERS
        assert not {"authorization", "cookie", "chatgpt-account-id"} & headers.keys()

    def test_should_not_read_an_endless_answer(self, server: _Server) -> None:
        server.reply_body = b"a" * (_ROUTE.max_reply_bytes * 2)

        reply = _development(server.server_port).post(_ROUTE, _REQUEST)

        assert len(reply.body) == _ROUTE.max_reply_bytes + 1

    def test_should_say_live_is_unavailable_when_nothing_listens(self) -> None:
        with _Server() as stopped:
            port = stopped.server_port

        with pytest.raises(domain.UnavailableError):
            _development(port).post(_ROUTE, _REQUEST)


def _service(
    *,
    port: int | None = None,
    request_signed_in: Callable[..., object] | None = None,
    settings: Mapping[str, object] | None = None,
) -> domain.LiveService:
    return composition.build_service(
        dev_address=(
            None if port is None else plugin_config.LiveDevAddress("127.0.0.1", port)
        ),
        request_signed_in=request_signed_in,
        hermes_version="1.0.6",
        get_setting=({} if settings is None else settings).get,
        now_ms=lambda: _NOW_MS,
    )


class TestChoosingWhereRequestsGo:
    async def test_should_never_use_the_sign_in_with_a_development_address(
        self, server: _Server
    ) -> None:
        hermes = _Hermes(_NotSignedInError())
        live = _service(
            port=server.server_port, request_signed_in=hermes.request_signed_in
        )

        call = await live.start(domain.Offer(sdp="v=0", language="en-US"))
        with pytest.raises(domain.UnavailableError):
            await live.was_told(_TELLING)

        assert call == domain.Call("rtc_dev", "v=0 answer")
        assert hermes.requests == []
        assert server.received is not None
        path, headers, _ = server.received
        assert path == _CHECK_PATH
        assert headers["user-agent"] == _IDENTITY["User-Agent"]

    async def test_should_send_calls_and_checks_with_the_sign_in(self) -> None:
        hermes = _Hermes(_NotSignedInError())
        live = _service(request_signed_in=hermes.request_signed_in)

        with pytest.raises(domain.NotSignedInError):
            await live.start(domain.Offer(sdp="v=0", language="en-US"))
        with pytest.raises(domain.NotSignedInError):
            await live.was_told(_TELLING)

        assert [args for args, _ in hermes.requests] == [
            ("openai-codex", "POST", f"https://chatgpt.com{_CALL_PATH}"),
            ("openai-codex", "POST", f"https://chatgpt.com{_CHECK_PATH}"),
        ]

    async def test_should_send_pilot_to_skydive_with_the_sign_in(self) -> None:
        hermes = _Hermes(_NotSignedInError())
        live = _service(request_signed_in=hermes.request_signed_in)

        with pytest.raises(domain.NotSignedInError):
            await live.start_pilot(_PILOT_OFFER)

        ((args, kwargs),) = hermes.requests
        assert args == ("openai-codex", "POST", "https://chatgpt.com/realtime/sd")
        assert kwargs["headers"] == {**_IDENTITY, "Accept": "application/json"}

    async def test_should_send_pilot_to_a_development_address(
        self, server: _Server
    ) -> None:
        server.reply_body = json.dumps(
            {"session": {"id": "rtc_dev"}, "transport": {"sdp": "v=0 answer"}}
        ).encode()
        live = _service(port=server.server_port)

        call = await live.start_pilot(_PILOT_OFFER)

        assert call == domain.Call("rtc_dev", "v=0 answer")
        assert server.received is not None
        assert server.received[0] == "/realtime/sd"

    async def test_should_not_check_when_hermes_cannot_attach_a_sign_in(self) -> None:
        live = _service()

        with pytest.raises(domain.UnavailableError):
            await live.was_told(_TELLING)


class TestModelSettings:
    @pytest.mark.parametrize(
        ("setting", "voice_model", "check_model"),
        [
            (None, "gpt-live-1.2-codex", "gpt-6-luna"),
            (" gpt-next ", "gpt-next", "gpt-next"),
            ("  ", "gpt-live-1.2-codex", "gpt-6-luna"),
            (7, "gpt-live-1.2-codex", "gpt-6-luna"),
        ],
    )
    async def test_should_use_a_changed_model_from_the_next_request(
        self, setting: object, voice_model: str, check_model: str
    ) -> None:
        hermes = _Hermes(_NotSignedInError())
        settings: dict[str, object] = {}
        live = _service(request_signed_in=hermes.request_signed_in, settings=settings)

        settings["live_model"] = setting
        with pytest.raises(domain.NotSignedInError):
            await live.start(domain.Offer(sdp="v=0", language="en-US"))
        settings["live_check_model"] = setting
        with pytest.raises(domain.NotSignedInError):
            await live.was_told(_TELLING)

        call, check = (kwargs["json"] for _, kwargs in hermes.requests)
        assert call["session"]["model"] == voice_model
        assert check["model"] == check_model

    @pytest.mark.parametrize(
        ("setting", "expected"),
        [
            (" skydive-next ", {"model": "skydive-next"}),
            (None, {}),
            ("  ", {}),
            (7, {}),
        ],
    )
    async def test_should_leave_pilots_model_to_openai_unless_one_is_set(
        self, setting: object, expected: dict[str, str]
    ) -> None:
        hermes = _Hermes(_NotSignedInError())
        live = _service(
            request_signed_in=hermes.request_signed_in,
            settings={"pilot_model": setting},
        )

        with pytest.raises(domain.NotSignedInError):
            await live.start_pilot(_PILOT_OFFER)

        ((_, kwargs),) = hermes.requests
        session = kwargs["json"]["session"]
        assert {
            name: value for name, value in session.items() if name == "model"
        } == expected
