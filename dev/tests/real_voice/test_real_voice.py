from __future__ import annotations

import base64
import contextlib
import dataclasses
import http.client
import http.server
import json
import os
import signal
import socket
import sys
import threading
import time
from typing import TYPE_CHECKING, Any, override

import pytest

from apollo_dev.real_voice import (
    domain,
    http_adapter,
    ledger_adapter,
    pilot_budget,
    ssh_adapter,
)

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Generator, Iterator

_ACCOUNT_ID = "synthetic-account"
_START_PATH = "/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas"
_CHECK_PATH = "/backend-api/codex/responses"
_PILOT_PATH = "/realtime/sd"
_ALLOWANCE_PATH = "/backend-api/wham/usage"
_PLUGIN_HEADERS = {
    "OpenAI-Alpha": "quicksilver=v2",
    "User-Agent": "HermesAgent/1.0.6",
    "originator": "hermes-agent",
}
_START_BODY = {"sdp": "v=0 private-offer", "session": {"instructions": "Sé breve"}}
_ANSWER = b"v=0 private-answer"
_PILOT_HEADERS = {
    "Accept": "application/json",
    "User-Agent": "HermesAgent/1.0.6",
    "originator": "hermes-agent",
}
_PILOT_BODY = {
    "session": {"type": "skydive", "context": "Screen: 720x1600. São Bento"},
    "transport": {"type": "webrtc", "dcid": 0, "sdp": "v=0 private-offer"},
}
_PILOT_ANSWER = {
    "session": {
        "id": "rtc_pilot",
        "context": "private context",
        "user": "user-synthetic",
    },
    "transport": {
        "type": "webrtc",
        "sdp": "v=0\r\nprivate-answer",
        "token": "private-token",
    },
    "account": _ACCOUNT_ID,
}
_CHECK_HEADERS = {
    "Accept": "text/event-stream",
    "User-Agent": "HermesAgent/1.0.6",
    "originator": "hermes-agent",
}
_CHECK_BODY = {"input": [{"text": "private result, at 8:15 in São Bento"}]}
_RESETS_AT = 1_798_743_088
_STARTED_AT = 1_798_000_000


@dataclasses.dataclass(frozen=True)
class _Received:
    method: str
    path: str
    headers: dict[str, str]
    body: bytes


class _OpenAi(http.server.ThreadingHTTPServer):
    def __init__(self) -> None:
        super().__init__(("127.0.0.1", 0), _OpenAiHandler)
        self.received: list[_Received] = []
        self.primary_percent = 3
        self.secondary_percent: int | None = None
        self.start_status = 201
        self.start_body = _ANSWER
        self.location: str | None = "/v1/live/rtc_first"
        self.hang_up_status = 101
        self.unfinished_hang_ups = 0
        self.empty_hang_up_answers = 0
        self.says_closed = True
        self.commands: list[object] = []
        self.is_starting = threading.Event()
        self.start_may_finish = threading.Event()
        self.start_may_finish.set()

    @property
    def url(self) -> str:
        return f"http://127.0.0.1:{self.server_port}"

    @property
    def paths(self) -> list[str]:
        return [request.path for request in self.received]


class _OpenAiHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self) -> None:
        openai = self._record()
        if self.path.startswith("/v1/live/"):
            self._hang_up(openai)
            return
        secondary = openai.secondary_percent
        payload = {
            "email": "someone@example.com",
            "user_id": "user-synthetic",
            "plan_type": "pro",
            "rate_limit": {
                "primary_window": _window(openai.primary_percent),
                "secondary_window": None if secondary is None else _window(secondary),
            },
        }
        self._send(200, json.dumps(payload).encode())

    def do_POST(self) -> None:
        openai = self._record()
        openai.is_starting.set()
        openai.start_may_finish.wait(5)
        self._send(openai.start_status, openai.start_body, openai.location)

    @override
    def log_message(self, format: str, *args: Any) -> None:
        pass

    def _record(self) -> _OpenAi:
        openai = self.server
        assert isinstance(openai, _OpenAi)
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        headers = dict(self.headers.items())
        openai.received.append(_Received(self.command, self.path, headers, body))
        return openai

    def _send(self, status: int, body: bytes, location: str | None = None) -> None:
        self.send_response(status)
        self.send_header("Content-Type", "application/sdp")
        self.send_header("Content-Length", str(len(body)))
        if location is not None:
            self.send_header("Location", location)
        self.end_headers()
        self.wfile.write(body)

    def _hang_up(self, openai: _OpenAi) -> None:
        if openai.unfinished_hang_ups > 0:
            openai.unfinished_hang_ups -= 1
            self.close_connection = True
            return
        if openai.empty_hang_up_answers > 0:
            openai.empty_hang_up_answers -= 1
            self._send(503, b"")
            return
        if openai.hang_up_status != 101:
            body = b'{"error":{"code":"not_allowed","message":"private"}}'
            self._send(openai.hang_up_status, body)
            return
        self.send_response(101)
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.end_headers()
        length = self.rfile.read(2)[1] & 0x7F
        mask = self.rfile.read(4)
        masked = self.rfile.read(length)
        command = bytes(byte ^ mask[at % 4] for at, byte in enumerate(masked))
        openai.commands.append(json.loads(command))
        said = json.dumps({"type": "delta", "delta": 'private "session.closed"'})
        messages = [said, "x" * 300, "x" * 70_000]
        if openai.says_closed:
            messages.append('{"type":"session.closed"}')
        for message in messages:
            self.wfile.write(_frame(message.encode()))
        self.close_connection = True


def _window(used_percent: int) -> dict[str, int]:
    return {"used_percent": used_percent, "reset_at": _RESETS_AT}


def _frame(data: bytes) -> bytes:
    if len(data) < 126:
        return bytes([0x81, len(data)]) + data
    if len(data) < 65_536:
        return bytes([0x81, 126]) + len(data).to_bytes(2, "big") + data
    return bytes([0x81, 127]) + len(data).to_bytes(8, "big") + data


def _stream(*events: dict[str, object]) -> bytes:
    return "".join(
        f"event: {event['type']}\ndata: {json.dumps(event)}\n\n" for event in events
    ).encode()


def _token(name: str, *, expires_in: int = 3600, **account: str) -> str:
    claims = {
        "exp": int(time.time()) + expires_in,
        "https://api.openai.com/auth": account,
    }
    payload = base64.urlsafe_b64encode(json.dumps(claims).encode()).decode()
    return f"{name}.{payload.rstrip('=')}.signature"


class _Clock:
    def __init__(self) -> None:
        self.waiting: list[tuple[float, Callable[[], None]]] = []
        self.seconds = 1000.0

    def now(self) -> float:
        return self.seconds

    def unix_seconds(self) -> int:
        return _STARTED_AT + int(self.seconds)

    def sleep(self, seconds: float) -> None:
        self.seconds += seconds

    def call_later(self, seconds: float, run: Callable[[], None]) -> _Clock:
        self.waiting.append((seconds, run))
        return self

    def cancel(self) -> None:
        pass


class _Bridge:
    def __init__(self, openai: _OpenAi, folder: pathlib.Path) -> None:
        self._folder = folder
        self.ledger = folder / "state" / "pilot.json"
        self.reports: list[str] = []
        self.clock = _Clock()
        self.sign_in(_token("fresh", chatgpt_account_id=_ACCOUNT_ID))
        self.replace_ssh("subprocess.run([sys.executable, '-B', '-'], check=True)")
        self.calls = domain.RealCalls(
            ssh_adapter.SshChatGpt(
                domain.LoginHost("my-hermes", str(folder / "auth.json")),
                ssh=(sys.executable, str(folder / "ssh.py")),
                addresses=ssh_adapter.OpenAiAddresses(
                    openai.url, f"{openai.url}/v1/live"
                ),
            ),
            domain.Limits(
                max_seconds=90,
                max_used_percent=50,
                pilot=pilot_budget.PilotBudget(sessions=3, minutes=2, seconds_each=50),
            ),
            ledger_adapter.FilePilotLedger(self.ledger),
            clock=self.clock,
            report=self.reports.append,
        )
        self.server = http_adapter.BridgeServer(0, self.calls)
        self.port = self.server.server_port

    def close(self) -> None:
        self.server.server_close()

    @property
    def sessions(self) -> object:
        return json.loads(self.ledger.read_text())["sessions"]

    @property
    def ssh_arguments(self) -> object:
        return json.loads((self._folder / "arguments.json").read_text())

    def sign_in(self, *pool: str, main: str = "") -> None:
        login = {
            "providers": {"openai-codex": {"tokens": {"access_token": main}}},
            "credential_pool": {
                "openai-codex": [{"access_token": token} for token in pool]
            },
        }
        (self._folder / "auth.json").write_text(json.dumps(login))

    def replace_ssh(self, action: str) -> None:
        arguments = str(self._folder / "arguments.json")
        (self._folder / "ssh.py").write_text(
            "import json, os, pathlib, subprocess, sys\n"
            f"pathlib.Path({arguments!r}).write_text(json.dumps(sys.argv[1:]))\n"
            f"{action}\n"
        )

    def ask(
        self, method: str, path: str, headers: dict[str, str], body: bytes = b""
    ) -> tuple[int, str | None, bytes]:
        with contextlib.closing(
            http.client.HTTPConnection("127.0.0.1", self.port)
        ) as connection:
            connection.request(method, path, body or None, headers)
            response = connection.getresponse()
            return response.status, response.getheader("Location"), response.read()

    def start(self) -> tuple[int, str | None, bytes]:
        headers = {**_PLUGIN_HEADERS, "Content-Type": "application/json"}
        return self.ask("POST", _START_PATH, headers, json.dumps(_START_BODY).encode())

    def start_pilot(self) -> tuple[int, str | None, bytes]:
        headers = {**_PILOT_HEADERS, "Content-Type": "application/json"}
        return self.ask("POST", _PILOT_PATH, headers, json.dumps(_PILOT_BODY).encode())

    def check(self) -> tuple[int, bytes]:
        headers = {**_CHECK_HEADERS, "Content-Type": "application/json"}
        body = json.dumps(_CHECK_BODY).encode()
        status, _, answer = self.ask("POST", _CHECK_PATH, headers, body)
        return status, answer


@contextlib.contextmanager
def _running(server: http.server.ThreadingHTTPServer) -> Generator[None]:
    with server:
        thread = threading.Thread(target=server.serve_forever, args=(0.01,))
        thread.start()
        yield
        server.shutdown()
        thread.join()


@pytest.fixture
def openai() -> Iterator[_OpenAi]:
    server = _OpenAi()
    with _running(server):
        yield server


@pytest.fixture
def bridge(openai: _OpenAi, tmp_path: pathlib.Path) -> Iterator[_Bridge]:
    bridge = _Bridge(openai, tmp_path)
    with _running(bridge.server):
        yield bridge


@pytest.fixture
def own_signals() -> Iterator[None]:
    signals = (signal.SIGINT, signal.SIGTERM)
    before = [signal.getsignal(number) for number in signals]
    yield
    for number, handler in zip(signals, before, strict=True):
        signal.signal(number, handler)


class TestStartingACall:
    def test_should_send_what_hermes_sends_and_return_the_answer(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        login = _token(
            "main",
            chatgpt_account_id=_ACCOUNT_ID,
            chatgpt_data_residency="eu",
            chatgpt_compute_residency="us",
        )
        bridge.sign_in(_token("pool"), main=login)

        assert bridge.start() == (201, "/v1/live/rtc_first", _ANSWER)

        identity = {
            "Host": openai.url.removeprefix("http://"),
            "Accept": "*/*",
            "Accept-Encoding": "gzip, deflate",
            "Connection": "keep-alive",
            "User-Agent": "HermesAgent/1.0.6",
            "originator": "hermes-agent",
            "Authorization": f"Bearer {login}",
            "ChatGPT-Account-ID": _ACCOUNT_ID,
            "x-openai-internal-codex-residency": "eu",
        }
        body = json.dumps(
            _START_BODY, ensure_ascii=False, separators=(",", ":")
        ).encode()
        assert openai.received == [
            _Received("GET", _ALLOWANCE_PATH, identity, b""),
            _Received(
                "POST",
                _START_PATH,
                {
                    **identity,
                    "OpenAI-Alpha": "quicksilver=v2",
                    "Content-Type": "application/json",
                    "Content-Length": str(len(body)),
                },
                body,
            ),
        ]

    def test_should_keep_ctrl_c_in_the_terminal_away_from_a_running_request(
        self, bridge: _Bridge
    ) -> None:
        bridge.replace_ssh(
            "os.getsid(0) == os.getpid() or sys.exit(1)\n"
            "subprocess.run([sys.executable, '-B', '-'], check=True)"
        )

        status, _, _ = bridge.start()

        assert status == 201

    def test_should_only_name_the_host_on_the_command_line(
        self, bridge: _Bridge
    ) -> None:
        bridge.start()

        assert bridge.ssh_arguments == [
            "-o",
            "BatchMode=yes",
            "--",
            "my-hermes",
            "/usr/bin/python3 -I -B -",
        ]

    def test_should_use_the_next_login_when_the_first_ones_do_not_work(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        fresh = _token("fresh")
        bridge.sign_in("not-a-token", _token("old", expires_in=-1), fresh)

        bridge.start()

        assert openai.received[1].headers["Authorization"] == f"Bearer {fresh}"

    def test_should_say_not_signed_in_without_asking_openai_when_all_expired(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.sign_in(_token("old", expires_in=-1))

        status, _, _ = bridge.start()

        assert (status, openai.received) == (401, [])

    @pytest.mark.parametrize(("primary", "secondary"), [(50, None), (3, 50)])
    def test_should_refuse_as_used_up_at_the_limit(
        self,
        bridge: _Bridge,
        openai: _OpenAi,
        primary: int,
        secondary: int | None,
    ) -> None:
        openai.primary_percent = primary
        openai.secondary_percent = secondary

        status, _, body = bridge.start()

        assert status == 429
        assert json.loads(body)["error"] == {
            "type": "usage_limit_reached",
            "message": "The limit of apollo-dev is reached",
            "resets_at": _RESETS_AT,
        }
        assert openai.paths == [_ALLOWANCE_PATH]

    def test_should_pass_on_a_refusal_without_private_parts(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.start_status = 429
        openai.start_body = json.dumps(
            {
                "error": {"type": "usage_limit_reached", "resets_at": _RESETS_AT},
                "voice_limit_message": {"description": "Ask someone@example.com"},
                "account": _ACCOUNT_ID,
            }
        ).encode()

        status, _, body = bridge.start()

        assert status == 429
        assert json.loads(body) == {
            "error": {"type": "usage_limit_reached", "resets_at": _RESETS_AT},
            "voice_limit_message": {"description": "Ask <hidden>"},
        }
        assert bridge.clock.waiting == []

    def test_should_keep_the_answer_when_the_call_could_not_be_ended_later(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.location = "/v1/live/not%20usable"

        status, _, body = bridge.start()

        assert status == 503
        assert _ANSWER not in body

    def test_should_not_start_for_a_web_page_in_a_browser(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        started, _, _ = bridge.ask("POST", _START_PATH, {}, b"{}")
        checked, _, _ = bridge.ask("POST", _CHECK_PATH, {}, b"{}")

        assert (started, checked, openai.received) == (400, 400, [])

    @pytest.mark.parametrize("name", ["evil.example", "evil.example:18000", ""])
    @pytest.mark.parametrize("path", [_START_PATH, _CHECK_PATH])
    def test_should_not_answer_under_a_foreign_host_name(
        self, bridge: _Bridge, openai: _OpenAi, path: str, name: str
    ) -> None:
        headers = {**_PLUGIN_HEADERS, "Host": name}

        status, _, _ = bridge.ask("POST", path, headers, b"{}")

        assert (status, openai.received) == (403, [])

    @pytest.mark.parametrize("name", ["localhost:18000", "host.docker.internal:18000"])
    def test_should_answer_under_its_own_names(
        self, bridge: _Bridge, name: str
    ) -> None:
        headers = {**_PLUGIN_HEADERS, "Host": name}

        status, _, _ = bridge.ask("POST", _START_PATH, headers, b"{}")

        assert status == 201

    @pytest.mark.parametrize(
        "action", ["sys.exit(1)", "sys.exit(255)", "print('Welcome!')"]
    )
    def test_should_be_unavailable_when_ssh_fails(
        self, bridge: _Bridge, action: str
    ) -> None:
        bridge.replace_ssh(action)

        status, _, _ = bridge.start()

        assert status == 503


class TestPilotCalls:
    @pytest.fixture(autouse=True)
    def skydive(self, openai: _OpenAi) -> None:
        openai.location = None
        openai.start_body = json.dumps(_PILOT_ANSWER).encode()

    def test_should_sign_in_and_return_only_the_session_id_and_the_sdp(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        status, location, body = bridge.start_pilot()

        assert (status, location) == (201, None)
        assert json.loads(body) == {
            "session": {"id": "rtc_pilot"},
            "transport": {"sdp": "v=0\r\nprivate-answer"},
        }
        assert openai.paths == [_ALLOWANCE_PATH, _PILOT_PATH]
        sent = openai.received[1]
        assert json.loads(sent.body) == _PILOT_BODY
        assert (
            sent.headers.items()
            >= {**_PILOT_HEADERS, "ChatGPT-Account-ID": _ACCOUNT_ID}.items()
        )
        assert sent.headers["Authorization"].startswith("Bearer ")

    def test_should_refuse_as_used_up_at_the_limit(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.primary_percent = 50

        status, _, body = bridge.start_pilot()

        assert status == 429
        assert json.loads(body)["error"]["resets_at"] == _RESETS_AT
        assert openai.paths == [_ALLOWANCE_PATH]

    def test_should_pass_on_a_refusal_without_private_parts(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.start_status = 403
        openai.start_body = json.dumps(
            {"error": {"message": "Not for user-synthetic"}, "account": _ACCOUNT_ID}
        ).encode()

        status, _, body = bridge.start_pilot()

        assert status == 403
        assert json.loads(body) == {"error": {"message": "Not for <hidden>"}}
        assert bridge.clock.waiting == []

    @pytest.mark.parametrize(
        "answer",
        [
            b"v=0 private-answer",
            b'["private-answer"]',
            b'{"transport": {"sdp": "v=0 private-answer"}}',
            b'{"session": {"id": 7}, "transport": {"sdp": "v=0 private-answer"}}',
            b'{"session": {"id": "rtc_pilot"}, "transport": {"sdp": "private-answer"}}',
            b'{"session": {"id": "rtc_pilot"}, "transport": null}',
        ],
        ids=[
            "not JSON",
            "not an object",
            "no session",
            "ID is no text",
            "no SDP",
            "no transport",
        ],
    )
    def test_should_keep_a_malformed_answer(
        self, bridge: _Bridge, openai: _OpenAi, answer: bytes
    ) -> None:
        openai.start_body = answer

        status, _, body = bridge.start_pilot()

        assert status == 503
        assert b"private-answer" not in body
        assert bridge.clock.waiting == []

    def test_should_compare_the_allowance_when_the_time_is_over(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.start_pilot()
        [(seconds, time_is_over)] = bridge.clock.waiting
        openai.primary_percent = 5

        time_is_over()
        bridge.calls.hang_up_all()

        assert seconds == 50
        assert openai.paths == [_ALLOWANCE_PATH, _PILOT_PATH, _ALLOWANCE_PATH]
        assert bridge.reports == [
            (
                "Pilot started for 50 s. 3% of the allowance is used. With this one, "
                "1 of 3 sessions and 0.8 of 2 minutes of the budget are spent."
            ),
            (
                "Pilot's time is over. A debug build of the app has ended it by "
                "itself. End any other on the device."
            ),
            "5% of the allowance is used, and 3% was before Pilot.",
        ]
        assert bridge.sessions == [
            {
                "started_at": _STARTED_AT + 1000,
                "seconds": 50,
                "used_percent_before": 3,
                "used_percent_after": 5,
            }
        ]

    def test_should_warn_when_it_stops_during_a_session(self, bridge: _Bridge) -> None:
        bridge.start_pilot()

        bridge.calls.hang_up_all()

        assert bridge.reports[1:] == [
            "PILOT MAY STILL BE RUNNING. Only the device can end it, so do that there.",
            "3% of the allowance is used, and 3% was before Pilot.",
        ]

    def test_should_run_one_session_at_a_time_even_after_a_restart(
        self, bridge: _Bridge, openai: _OpenAi, tmp_path: pathlib.Path
    ) -> None:
        bridge.start_pilot()
        bridge.clock.seconds += 20
        with contextlib.closing(_Bridge(openai, tmp_path)) as restarted:
            restarted.clock.seconds = bridge.clock.seconds
            with _running(restarted.server):
                status, _, body = restarted.start_pilot()
        bridge.clock.seconds += 30

        later, _, _ = bridge.start_pilot()

        reason = "Another Pilot session may still be running for 30 s."
        assert (status, later) == (409, 201)
        assert json.loads(body) == {"error": {"message": reason}}
        assert restarted.reports == [f"Refused Pilot: {reason}"]
        assert openai.paths.count(_PILOT_PATH) == 2

    def test_should_stay_within_the_minutes_of_the_budget(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        for _ in range(2):
            bridge.start_pilot()
            bridge.clock.seconds += 50

        status, _, _ = bridge.start_pilot()

        assert status == 409
        assert openai.paths.count(_PILOT_PATH) == 2
        assert bridge.reports[-1] == (
            "Refused Pilot: Another 50 s don't fit into the budget for Pilot: "
            "1.7 of 2 minutes are used."
        )

    def test_should_not_count_what_skydive_refused(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.start_status = 403

        bridge.start_pilot()

        assert bridge.sessions == []

    def test_should_count_a_session_that_may_have_started(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.start_body = b"nonsense"

        bridge.start_pilot()

        assert bridge.sessions != []

    def test_should_tell_apart_sessions_right_after_each_other(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.start_pilot()
        bridge.clock.seconds += 50
        bridge.start_pilot()
        [(_, first_is_over), (_, second_is_over)] = bridge.clock.waiting

        for finish, percent in ((first_is_over, 5), (second_is_over, 8)):
            openai.primary_percent = percent
            finish()

        assert bridge.reports[-1] == (
            "8% of the allowance is used, and 3% was before Pilot."
        )
        assert bridge.sessions == [
            {
                "started_at": _STARTED_AT + started_at,
                "seconds": 50,
                "used_percent_before": 3,
                "used_percent_after": after,
            }
            for started_at, after in ((1000, 5), (1050, 8))
        ]

    @pytest.mark.parametrize(
        "spent",
        ["", "nonsense", "{}", '{"session": [], "sessions": []}'],
        ids=["empty", "not JSON", "nothing in it", "unknown field"],
    )
    def test_should_refuse_when_it_cannot_read_what_was_spent(
        self, bridge: _Bridge, openai: _OpenAi, spent: str
    ) -> None:
        bridge.ledger.parent.mkdir()
        bridge.ledger.write_text(spent)

        status, _, _ = bridge.start_pilot()

        assert status == 409
        assert bridge.ledger.read_text() == spent
        assert openai.paths == [_ALLOWANCE_PATH]


def test_should_stay_within_the_sessions_of_the_budget() -> None:
    budget = pilot_budget.PilotBudget(sessions=2, minutes=60, seconds_each=10)
    sessions = tuple(pilot_budget.PilotSession(at, 10, 3) for at in (0, 10, 20))

    spent = pilot_budget.spend(budget, sessions[:1], sessions[1])

    assert spent == pilot_budget.Spent(sessions=2, seconds=20)
    with pytest.raises(pilot_budget.PilotRefusedError, match="All 2 Pilot sessions"):
        pilot_budget.spend(budget, sessions[:2], sessions[2])


class TestCheckingWhatWasHeard:
    def test_should_send_the_result_and_return_only_what_the_model_wrote(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.start_status = 200
        openai.start_body = _stream(
            {"type": "response.created", "response": {"user": "user-synthetic"}},
            {"type": "response.output_text.delta", "delta": "Write to é", "id": "1"},
            {"type": "response.output_text.delta", "delta": "@example.com"},
            {"type": "response.output_text.done", "text": "Write to é@example.com"},
            {"type": "response.completed", "response": {"user": "user-synthetic"}},
        )

        status, answer = bridge.check()

        assert status == 200
        assert [
            json.loads(line.removeprefix(b"data: "))
            for line in answer.splitlines()
            if line
        ] == [
            {"type": "response.output_text.delta", "delta": "Write to é"},
            {"type": "response.output_text.delta", "delta": "@example.com"},
            {"type": "response.completed"},
        ]
        assert openai.paths == [_ALLOWANCE_PATH, _CHECK_PATH]
        sent = openai.received[1]
        assert json.loads(sent.body) == _CHECK_BODY
        assert (
            sent.headers.items()
            >= {**_CHECK_HEADERS, "ChatGPT-Account-ID": _ACCOUNT_ID}.items()
        )

    def test_should_write_and_report_nothing_about_a_check(
        self, bridge: _Bridge, tmp_path: pathlib.Path
    ) -> None:
        bridge.check()

        assert bridge.reports == []
        assert sorted(path.name for path in tmp_path.iterdir()) == [
            "arguments.json",
            "auth.json",
            "ssh.py",
        ]
        assert "private" not in str(bridge.ssh_arguments)

    def test_should_check_the_allowance_once_a_minute(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.check()
        bridge.clock.seconds += 59
        bridge.check()
        openai.primary_percent = 50
        bridge.clock.seconds += 1

        status, body = bridge.check()

        assert status == 429
        assert json.loads(body)["error"]["resets_at"] == _RESETS_AT
        assert openai.paths == [
            _ALLOWANCE_PATH,
            _CHECK_PATH,
            _CHECK_PATH,
            _ALLOWANCE_PATH,
        ]
        assert bridge.reports == ["Refused a check: 50% of the allowance is used."]

    def test_should_pass_on_a_refused_check_without_private_parts(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.start_status = 400
        openai.start_body = json.dumps(
            {"error": {"message": "Not for user-synthetic"}, "account": _ACCOUNT_ID}
        ).encode()

        status, body = bridge.check()

        assert status == 400
        assert json.loads(body) == {"error": {"message": "Not for <hidden>"}}
        assert bridge.reports == ["ChatGPT refused a check with HTTP 400."]


class TestEndingACall:
    def test_should_hang_up_when_the_time_is_over(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.start()
        [(seconds, time_is_over)] = bridge.clock.waiting

        time_is_over()

        assert seconds == 90
        assert openai.paths[2:] == ["/v1/live/rtc_first"]
        assert (
            openai.received[2].headers.items()
            >= {
                **_PLUGIN_HEADERS,
                "Authorization": openai.received[1].headers["Authorization"],
                "ChatGPT-Account-ID": _ACCOUNT_ID,
            }.items()
        )
        assert openai.commands == [{"type": "session.close"}]
        assert bridge.reports == [
            "Call 1 started. 3% of the allowance is used.",
            "Call 1: closed.",
        ]

    def test_should_hang_up_only_running_calls_when_it_stops(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.start()
        openai.location = "/v1/live/rtc_second"
        bridge.start()
        _, end_first = bridge.clock.waiting[0]
        end_first()

        bridge.calls.hang_up_all()

        hang_ups = [path for path in openai.paths if path.startswith("/v1/live/")]
        assert hang_ups == ["/v1/live/rtc_first", "/v1/live/rtc_second"]

    def test_should_leave_alone_what_the_caller_ended(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.start()
        openai.location = "/v1/live/rtc_second"
        bridge.start()

        bridge.calls.forget("rtc_first")
        bridge.calls.hang_up_all()

        hang_ups = [path for path in openai.paths if path.startswith("/v1/live/")]
        assert hang_ups == ["/v1/live/rtc_second"]

    @pytest.mark.usefixtures("own_signals")
    @pytest.mark.parametrize("stop", [signal.SIGINT, signal.SIGTERM])
    def test_should_hang_up_when_stopped_while_a_connection_is_idle(
        self,
        openai: _OpenAi,
        tmp_path: pathlib.Path,
        stop: signal.Signals,
    ) -> None:
        with (
            contextlib.closing(_Bridge(openai, tmp_path)) as bridge,
            contextlib.closing(socket.socket()) as idle,
        ):

            def start_and_stop(port: int) -> None:
                bridge.port = port
                bridge.start()
                idle.connect(("127.0.0.1", port))
                idle.sendall(b"POST / HTTP/1.1\r\nContent-Length: 9\r\n\r\n")
                bridge.ask("POST", "/", {})
                os.kill(os.getpid(), stop)

            http_adapter.serve(
                bridge.calls,
                0,
                announce=lambda port: threading.Thread(
                    target=start_and_stop, args=(port,)
                ).start(),
                idle_seconds=0.2,
            )

        assert openai.commands == [{"type": "session.close"}]

    @pytest.mark.usefixtures("own_signals")
    @pytest.mark.parametrize("stop", ["SIGINT", "SIGTERM"])
    def test_should_hang_up_in_the_background_when_stopped_twice(
        self, bridge: _Bridge, openai: _OpenAi, stop: str
    ) -> None:
        def stop_while_talking() -> None:
            with http_adapter.serving_in_background(bridge.calls) as port:
                bridge.port = port
                bridge.start()
                bridge.replace_ssh(
                    "import signal\n"
                    f"os.kill(os.getppid(), signal.{stop})\n"
                    "subprocess.run([sys.executable, '-B', '-'], check=True)"
                )
                raise KeyboardInterrupt

        with pytest.raises(KeyboardInterrupt):
            stop_while_talking()

        assert openai.commands == [{"type": "session.close"}]
        assert bridge.reports[1:] == ["Call 1: closed."]

    @pytest.mark.usefixtures("own_signals")
    def test_should_hang_up_a_call_that_starts_while_stopping(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        openai.start_may_finish.clear()
        with http_adapter.serving_in_background(bridge.calls) as port:
            bridge.port = port
            caller = threading.Thread(target=bridge.start)
            caller.start()
            assert openai.is_starting.wait(5)
            threading.Timer(0.8, openai.start_may_finish.set).start()
        caller.join()

        assert openai.commands == [{"type": "session.close"}]

    @pytest.mark.parametrize(
        ("status", "reports"),
        [
            (404, ["Call 1: already over."]),
            (
                403,
                [
                    "ChatGPT refused to hang up: HTTP 403 not_allowed",
                    "CALL 1 MAY STILL BE RUNNING. End it on the device.",
                ],
            ),
            (
                503,
                [
                    "ChatGPT refused to hang up: HTTP 503 not_allowed",
                    "CALL 1 MAY STILL BE RUNNING. End it on the device.",
                ],
            ),
        ],
    )
    def test_should_say_how_it_went_without_trying_again(
        self, bridge: _Bridge, openai: _OpenAi, status: int, reports: list[str]
    ) -> None:
        bridge.start()
        openai.hang_up_status = status

        bridge.calls.hang_up_all()

        assert bridge.reports[1:] == reports
        assert len(openai.received) == 3

    @pytest.mark.parametrize(
        ("empty_answers", "report"),
        [(3, "Call 1: over for a while."), (2, "Call 1: closed.")],
    )
    def test_should_ask_again_before_it_takes_a_call_for_long_over(
        self, bridge: _Bridge, openai: _OpenAi, empty_answers: int, report: str
    ) -> None:
        bridge.start()
        openai.empty_hang_up_answers = empty_answers

        bridge.calls.hang_up_all()

        assert bridge.reports[1:] == [report]

    def test_should_warn_when_openai_forgot_the_call_only_in_its_last_answer(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.start()
        openai.unfinished_hang_ups = 2
        openai.empty_hang_up_answers = 1

        bridge.calls.hang_up_all()

        assert len(openai.received) == 5
        assert (
            bridge.reports[-1] == "CALL 1 MAY STILL BE RUNNING. End it on the device."
        )

    def test_should_not_take_a_lost_connection_for_a_closed_call(
        self, bridge: _Bridge, openai: _OpenAi
    ) -> None:
        bridge.start()
        openai.says_closed = False

        bridge.calls.hang_up_all()

        assert (
            bridge.reports[-1] == "CALL 1 MAY STILL BE RUNNING. End it on the device."
        )

    def test_should_try_again_when_the_host_cannot_be_reached(
        self, bridge: _Bridge
    ) -> None:
        bridge.start()
        bridge.replace_ssh("sys.stderr.write('no route'); sys.exit(255)")

        bridge.calls.hang_up_all()

        assert bridge.reports[1:] == [
            *["Hanging up failed: SSH failed: no route"] * 3,
            "CALL 1 MAY STILL BE RUNNING. End it on the device.",
        ]
