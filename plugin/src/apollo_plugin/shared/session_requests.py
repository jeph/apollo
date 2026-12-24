from __future__ import annotations

import asyncio
import dataclasses
import threading
import weakref
from typing import Generic, TypeVar

_AnswerT = TypeVar("_AnswerT")


class RequestQueue:
    # A session shows one conversation, and a request ends when it shows another, so
    # one request per conversation also means one per session.
    def __init__(self) -> None:
        self._turns: weakref.WeakValueDictionary[str, asyncio.Lock] = (
            weakref.WeakValueDictionary()
        )

    def turn(self, conversation_id: str) -> asyncio.Lock:
        return self._turns.setdefault(conversation_id, asyncio.Lock())


class SendPermit:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._is_open = True

    def use(self) -> bool:
        return self._close()

    def revoke(self) -> bool:
        return self._close()

    def _close(self) -> bool:
        with self._lock:
            was_open = self._is_open
            self._is_open = False
            return was_open


@dataclasses.dataclass(frozen=True)
class _Pending(Generic[_AnswerT]):
    session: object
    answer: asyncio.Future[_AnswerT]


class SessionRequests(Generic[_AnswerT]):
    def __init__(self, timeout_seconds: float) -> None:
        self._timeout_seconds = timeout_seconds
        self._pending: dict[str, _Pending[_AnswerT]] = {}

    async def wait(
        self, request_id: str, session: object, *, timed_out: _AnswerT
    ) -> _AnswerT:
        answer = asyncio.Future[_AnswerT]()
        self._pending[request_id] = _Pending(session, answer)
        try:
            async with asyncio.timeout(self._timeout_seconds):
                return await answer
        except TimeoutError:
            return timed_out
        finally:
            del self._pending[request_id]

    def answer(self, session: object, request_id: str, answer: _AnswerT) -> bool:
        pending = self._pending.get(request_id)
        if pending is None or pending.session is not session or pending.answer.done():
            return False
        pending.answer.set_result(answer)
        return True

    def end(self, session: object, answer: _AnswerT) -> None:
        for request_id in self._pending:
            self.answer(session, request_id, answer)
