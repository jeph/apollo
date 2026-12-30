from __future__ import annotations

from typing import TYPE_CHECKING, Protocol

from apollo_plugin.android_control import domain
from apollo_plugin.shared import session_requests

if TYPE_CHECKING:
    from collections.abc import Callable

ACTION_TIMEOUT_SECONDS = 150.0


class ActionSender(Protocol):
    def send(
        self, request_id: str, conversation_id: str, action: domain.Action
    ) -> object | None: ...


class AndroidControlService:
    def __init__(
        self,
        *,
        sender: ActionSender,
        queue: session_requests.RequestQueue,
        next_id: Callable[[], str],
        timeout_seconds: float = ACTION_TIMEOUT_SECONDS,
    ) -> None:
        self._sender = sender
        self._queue = queue
        self._next_id = next_id
        self._requests = session_requests.SessionRequests[domain.Report](
            timeout_seconds
        )

    async def act(
        self,
        conversation_id: str,
        action: domain.Action,
        permit: session_requests.SendPermit,
    ) -> domain.Report:
        request_id = self._next_id()
        async with self._queue.turn(conversation_id):
            session = (
                self._sender.send(request_id, conversation_id, action)
                if permit.use()
                else None
            )
            if session is None:
                return domain.Report(error=domain.AndroidControlError.UNAVAILABLE)
            return await self._requests.wait(
                request_id,
                session,
                timed_out=domain.Report(error=domain.AndroidControlError.TIMED_OUT),
            )

    def report(self, session: object, request_id: str, report: domain.Report) -> bool:
        return self._requests.answer(session, request_id, report)

    def withdraw(self, session: object) -> None:
        self._requests.end(
            session, domain.Report(error=domain.AndroidControlError.INTERRUPTED)
        )

    def disconnect(self, session: object) -> None:
        self._requests.end(
            session, domain.Report(error=domain.AndroidControlError.DISCONNECTED)
        )
