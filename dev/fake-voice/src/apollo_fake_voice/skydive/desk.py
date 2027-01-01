from __future__ import annotations

import collections
import dataclasses
from typing import TYPE_CHECKING, Protocol

from apollo_fake_voice.calls import desk as calls_desk
from apollo_fake_voice.calls import record
from apollo_fake_voice.calls import scripts as calls_scripts
from apollo_fake_voice.skydive import conversation, pictures, scripts

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping

    from apollo_fake_voice.calls import events


@dataclasses.dataclass(frozen=True)
class Offer:
    sdp: str
    platform: str
    picture_size: pictures.Size
    session: Mapping[str, object]
    headers: Mapping[str, object]


class Session(record.CallRecord):
    def __init__(
        self,
        session_id: str,
        offer: Offer,
        script: scripts.Script,
        ids: events.IdGenerator,
        clock: record.Clock,
    ) -> None:
        super().__init__(session_id, clock)
        self.offer = offer
        self.pictures = pictures.Pictures(offer.picture_size)
        self.conversation = conversation.Conversation(
            script,
            ids,
            self.pictures,
            conversation.SessionCreated(session_id, offer.session),
        )


class Connector(Protocol):
    async def connect(self, session: Session) -> str: ...

    async def hang_up_all(self, reason: str) -> None: ...


class UsageReader(Protocol):
    def __call__(
        self, allowance: calls_desk.Allowance | None = None
    ) -> calls_desk.Usage: ...


class SkydiveDesk:
    def __init__(
        self,
        connector: Connector,
        clock: record.Clock,
        ids: events.IdGenerator,
        usage: UsageReader,
    ) -> None:
        self._connector = connector
        self._clock = clock
        self._ids = ids
        self._usage = usage
        self._scripts: collections.deque[scripts.Script] = collections.deque()
        self.sessions: list[Session] = []

    def enqueue(self, queued: Iterable[scripts.Script]) -> int:
        self._scripts.extend(queued)
        return len(self._scripts)

    async def reset(self) -> None:
        self._scripts.clear()
        self.sessions.clear()
        await self._connector.hang_up_all("reset")

    def cue(self) -> Session:
        for session in reversed(self.sessions):
            if session.is_on:
                session.conversation.cue()
                return session
        msg = "No session is on that could get the cue."
        raise calls_desk.UnknownCallError(msg)

    def find_session(self, session_id: str) -> Session:
        for session in self.sessions:
            if session.id == session_id:
                return session
        msg = f"Unknown session {session_id!r}."
        raise calls_desk.UnknownCallError(msg)

    async def start(self, offer: Offer) -> calls_desk.Answered | calls_scripts.Refusal:
        script = self._next_script()
        session = Session(
            self._ids.next_id("rtc_u0"), offer, script, self._ids, self._clock
        )
        if script.refusal is not None:
            session.refuse(script.refusal)
            self.sessions.append(session)
            return script.refusal
        answer = await self._connector.connect(session)
        self.sessions.append(session)
        return calls_desk.Answered(session.id, answer)

    def _next_script(self) -> scripts.Script:
        usage = self._usage()
        if usage.used_percent >= calls_desk.USED_UP_PERCENT:
            return scripts.Script(refusal=calls_scripts.UsedUp(usage.resets_at))
        return self._scripts.popleft() if self._scripts else scripts.DEFAULT_SCRIPT

    def usage_of(self, used_up: calls_scripts.UsedUp) -> calls_desk.Usage:
        return self._usage(
            calls_desk.Allowance(calls_desk.USED_UP_PERCENT, used_up.resets_at)
        )
