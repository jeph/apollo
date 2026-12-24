from __future__ import annotations

import dataclasses
import enum
import re
import threading
import urllib.parse
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

DEFAULT_LOGIN_PATH = "~/.hermes/auth.json"
DEFAULT_MAX_SECONDS = 120
DEFAULT_MAX_USED_PERCENT = 80

_HANG_UP_ATTEMPTS = 3
_SUCCESS = range(200, 300)
_CALL_ID = re.compile(r"[A-Za-z0-9_-]{1,128}")


class NotSignedInError(RuntimeError):
    pass


class LoginHostError(RuntimeError):
    pass


class HangUpRefusedError(RuntimeError):
    pass


@dataclasses.dataclass(frozen=True)
class LoginHost:
    address: str
    login_path: str = DEFAULT_LOGIN_PATH


@dataclasses.dataclass(frozen=True)
class Limits:
    max_seconds: int = DEFAULT_MAX_SECONDS
    max_used_percent: int = DEFAULT_MAX_USED_PERCENT


@dataclasses.dataclass(frozen=True)
class StartRequest:
    headers: Mapping[str, str]
    body: bytes = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class Reply:
    status: int
    content_type: str
    body: bytes = dataclasses.field(repr=False)
    location: str | None = dataclasses.field(default=None, repr=False)


@dataclasses.dataclass(frozen=True)
class UsedShare:
    percent: int
    resets_at: int


class HangUp(enum.Enum):
    CLOSED = "closed"
    ALREADY_OVER = "already over"


@dataclasses.dataclass(frozen=True)
class StartedCall:
    id: str
    headers: Mapping[str, str]


class ChatGpt(Protocol):
    def start(self, request: StartRequest) -> Reply: ...

    def allowance(self, headers: Mapping[str, str]) -> Reply: ...

    def hang_up(self, call: StartedCall) -> HangUp: ...


class Timer(Protocol):
    def cancel(self) -> None: ...


@dataclasses.dataclass(frozen=True)
class _RunningCall:
    call: StartedCall
    timer: Timer


class RealCalls:
    def __init__(
        self,
        chatgpt: ChatGpt,
        limits: Limits,
        *,
        read_used_share: Callable[[Reply], UsedShare],
        call_later: Callable[[float, Callable[[], None]], Timer],
        report: Callable[[str], None],
    ) -> None:
        self._chatgpt = chatgpt
        self._limits = limits
        self._read_used_share = read_used_share
        self._call_later = call_later
        self._report = report
        self._lock = threading.Lock()
        self._started = 0
        self._running: dict[int, _RunningCall] = {}

    def allowance(self, headers: Mapping[str, str]) -> Reply:
        return self._chatgpt.allowance(headers)

    def start(self, request: StartRequest) -> Reply | UsedShare:
        used = self._read_used_share(self._chatgpt.allowance(request.headers))
        if used.percent >= self._limits.max_used_percent:
            self._report(f"Refused a call: {used.percent}% of the allowance is used.")
            return used
        reply = self._chatgpt.start(request)
        if reply.status not in _SUCCESS:
            self._report(f"ChatGPT refused a call with HTTP {reply.status}.")
            return reply
        number = self._end_in_time(StartedCall(_call_id(reply), request.headers))
        self._report(
            f"Call {number} started. {used.percent}% of the allowance is used."
        )
        return reply

    def forget(self, call_id: str) -> None:
        with self._lock:
            for number, running in tuple(self._running.items()):
                if running.call.id == call_id:
                    running.timer.cancel()
                    del self._running[number]

    def hang_up_all(self) -> None:
        with self._lock:
            numbers = tuple(self._running)
        for number in numbers:
            self._hang_up(number)

    def _end_in_time(self, call: StartedCall) -> int:
        with self._lock:
            self._started += 1
            number = self._started
            timer = self._call_later(
                self._limits.max_seconds, lambda: self._hang_up(number)
            )
            self._running[number] = _RunningCall(call, timer)
            return number

    def _hang_up(self, number: int) -> None:
        with self._lock:
            running = self._running.pop(number, None)
        if running is None:
            return
        running.timer.cancel()
        outcome = self._try_to_hang_up(running.call)
        if outcome is None:
            self._report(f"CALL {number} MAY STILL BE RUNNING. End it on the phone.")
        else:
            self._report(f"Call {number}: {outcome.value}.")

    def _try_to_hang_up(self, call: StartedCall) -> HangUp | None:
        for _ in range(_HANG_UP_ATTEMPTS):
            try:
                return self._chatgpt.hang_up(call)
            except HangUpRefusedError as error:
                self._report(f"ChatGPT refused to hang up: {error}")
                return None
            except (NotSignedInError, LoginHostError) as error:
                self._report(f"Hanging up failed: {error}")
        return None


def _call_id(reply: Reply) -> str:
    path = urllib.parse.urlsplit(reply.location or "").path
    call_id = path.rstrip("/").rpartition("/")[2]
    if not _CALL_ID.fullmatch(call_id):
        msg = "ChatGPT started a call without a usable call ID."
        raise LoginHostError(msg)
    return call_id
