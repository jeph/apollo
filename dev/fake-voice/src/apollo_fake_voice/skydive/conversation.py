from __future__ import annotations

import collections
import dataclasses
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Iterator, Mapping


@dataclasses.dataclass(frozen=True)
class SessionCreated:
    session_id: str
    session: Mapping[str, object]


@dataclasses.dataclass(frozen=True)
class InputAccepted:
    client_event_id: str


@dataclasses.dataclass(frozen=True)
class EventRejected:
    client_event_id: str | None


type Event = SessionCreated | InputAccepted | EventRejected


@dataclasses.dataclass(frozen=True)
class Input:
    event_id: str


@dataclasses.dataclass(frozen=True)
class Report:
    pass


@dataclasses.dataclass(frozen=True)
class Invalid:
    event_id: str | None = None


type ClientEvent = Input | Report | Invalid


class Conversation:
    def __init__(self, created: SessionCreated) -> None:
        self._waiting: collections.deque[Event] = collections.deque([created])

    def receive(self, event: ClientEvent) -> None:
        match event:
            case Input(event_id=event_id):
                self._waiting.append(InputAccepted(event_id))
            case Invalid(event_id=event_id):
                self._waiting.append(EventRejected(event_id))

    def tick(self) -> Iterator[Event]:
        while self._waiting:
            yield self._waiting.popleft()
