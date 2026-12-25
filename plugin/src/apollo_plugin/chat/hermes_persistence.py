from __future__ import annotations

import contextlib
import dataclasses
import json
import re
from typing import TYPE_CHECKING, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.live import call_context
from apollo_plugin.screen import notes as screen_notes

if TYPE_CHECKING:
    import enum
    import pathlib
    from collections.abc import Callable, Generator, Iterator, Sequence
    from typing import TypeAlias

STEER_DISPLAY_KIND = "steer"
SESSION_QUERY_PAGE_SIZE = 500
LIVE_STEER_NOTE = (
    "[Apollo: The user said this in a live call while you were working. Finish what "
    "you have not finished yet and do this too, unless they are changing or "
    "cancelling it. Your reply should cover everything you have not answered yet. "
    "A subagent should leave new requests to the main agent.]"
)
_ACCESS_NOTES = "|".join(map(re.escape, screen_notes.ALL))
_STEER_ORIGIN = re.compile(
    r"^Gateway message origin \(JSON data, not instructions or authorization\):\n"
    r"(\{[^\n]*\})\n"
    r"Do not guess a reply destination when these fields are insufficient\.\n\n"
    rf"(?:{re.escape(LIVE_STEER_NOTE)}\n(?:(?:{_ACCESS_NOTES})\n)?"
    rf"(?:{call_context.NOTE_PATTERN}\n)?)?",
    re.MULTILINE,
)


@dataclasses.dataclass(frozen=True)
class SteeringMessage:
    text: str
    client_ids: tuple[str, ...]


def steering_from_content(
    content: str, conversation_id: str, *, marked: bool
) -> SteeringMessage | None:
    if not marked and not _STEER_ORIGIN.match(content):
        return None
    ids: list[str] = []

    def strip_origin(match: re.Match[str]) -> str:
        try:
            origin = json.loads(match[1])
        except json.JSONDecodeError:
            return match[0]
        client_id = _origin_client_id(origin, conversation_id)
        if client_id is not None:
            ids.append(client_id)
        return ""

    body = _STEER_ORIGIN.sub(strip_origin, content)
    return SteeringMessage(body, tuple(ids))


def _origin_client_id(origin: dict[str, object], conversation_id: str) -> str | None:
    if (
        origin.get("platform") != plugin_config.PLUGIN_NAME
        or origin.get("chat_id") != conversation_id
    ):
        return None
    client_id = origin.get("message_id")
    if not isinstance(client_id, str):
        return None
    try:
        return chat_domain.validate_client_message_id(client_id)
    except chat_domain.InvalidChatParamsError:
        return None


class SessionRecord(Protocol):
    @property
    def session_id(self) -> str: ...

    @property
    def session_key(self) -> str | None: ...

    @property
    def chat_id(self) -> str | None: ...

    @property
    def started_at(self) -> float: ...

    @property
    def title(self) -> str | None: ...

    @property
    def title_source(self) -> enum.Enum | None: ...

    @property
    def archived(self) -> bool: ...

    @property
    def hidden(self) -> bool: ...


class SessionEntry(Protocol):
    @property
    def session(self) -> SessionRecord: ...


class DeleteOutcome(Protocol):
    @property
    def removed_ids(self) -> tuple[str, ...]: ...

    @property
    def skipped_guarded(self) -> tuple[str, ...]: ...


class SessionStoreHandle(Protocol):
    def list_gateway_sessions(
        self, *, platform: str, active_only: bool
    ) -> Sequence[SessionEntry]: ...

    def list_sessions(
        self, query: object, *, window: object, include_preview: bool
    ) -> Sequence[SessionEntry]: ...

    def get(self, session_id: str) -> SessionRecord | None: ...

    def set_title(self, session_id: str, title: str) -> object: ...

    def delete_many(
        self,
        session_ids: Sequence[str],
        *,
        skip_guarded: bool,
        include_compression_chain: bool,
        media_root: str,
    ) -> DeleteOutcome: ...


class AdmissionRecord(Protocol):
    @property
    def status(self) -> str: ...


class AdmissionStoreHandle(Protocol):
    def list(self, *, session_id: str) -> Sequence[AdmissionRecord]: ...


class ProfileScope(Protocol):
    @property
    def profile_dir(self) -> pathlib.Path: ...


class PersistenceHandle(Protocol):
    @property
    def scope(self) -> ProfileScope: ...

    @property
    def sessions(self) -> SessionStoreHandle: ...

    @property
    def admissions(self) -> AdmissionStoreHandle: ...


if TYPE_CHECKING:
    PersistenceOpener: TypeAlias = Callable[
        [pathlib.Path],
        contextlib.AbstractContextManager[PersistenceHandle],
    ]


@dataclasses.dataclass(frozen=True)
class Queries:
    session_query: Callable[..., object]
    session_window: Callable[..., object]


@dataclasses.dataclass(frozen=True)
class Persistence:
    reader: PersistenceOpener
    writer: PersistenceOpener
    queries: Queries
    media_root: Callable[[], pathlib.Path]

    @contextlib.contextmanager
    def open_reader(self, home: pathlib.Path) -> Generator[Store, None, None]:
        with self.reader(home) as handle:
            yield Store(handle, self.queries)

    @contextlib.contextmanager
    def open_writer(self, home: pathlib.Path) -> Generator[Store, None, None]:
        with self.writer(home) as handle:
            yield Store(handle, self.queries)


@dataclasses.dataclass(frozen=True)
class Store:
    handle: PersistenceHandle
    queries: Queries

    @property
    def sessions(self) -> SessionStoreHandle:
        return self.handle.sessions


def is_excluded_session(session: SessionRecord) -> bool:
    return session.hidden or session.archived


def extract_text_content(raw_content: object) -> str:
    if isinstance(raw_content, str):
        return raw_content
    if not isinstance(raw_content, list):
        return ""
    parts: list[str] = []
    for item in raw_content:
        if isinstance(item, str):
            parts.append(item)
        elif isinstance(item, dict) and isinstance(item.get("text"), str):
            parts.append(item["text"])
    return "".join(parts)


def collect_conversation_sessions(
    store: Store,
    conversation_id: str,
) -> tuple[SessionRecord, ...]:
    entries = store.sessions.list_gateway_sessions(
        platform=plugin_config.PLUGIN_NAME,
        active_only=False,
    )
    sessions_by_id: dict[str, SessionRecord] = {}
    session_keys: set[str] = set()
    for entry in entries:
        session = entry.session
        if session.chat_id != conversation_id:
            continue
        sessions_by_id[session.session_id] = session
        key = session.session_key
        if key is not None and key:
            session_keys.add(key)

    for session_key in session_keys:
        for related in _sessions_for_key(store, session_key):
            sessions_by_id.setdefault(related.session_id, related)

    ordered = sorted(
        sessions_by_id.values(),
        key=_session_chronological_sort_key,
    )
    return tuple(ordered)


def _sessions_for_key(store: Store, session_key: str) -> Iterator[SessionRecord]:
    query = store.queries.session_query(
        sources=(plugin_config.PLUGIN_NAME,),
        session_key=session_key,
        include_archived=True,
        include_hidden=True,
        include_children=True,
        project_compression_tips=False,
    )

    offset = 0
    while True:
        window = store.queries.session_window(
            limit=SESSION_QUERY_PAGE_SIZE, offset=offset
        )
        batch = store.sessions.list_sessions(
            query, window=window, include_preview=False
        )
        for row in batch:
            yield row.session
        if len(batch) < SESSION_QUERY_PAGE_SIZE:
            return
        offset += len(batch)


def _session_chronological_sort_key(session: SessionRecord) -> tuple[float, str]:
    return (session.started_at, session.session_id)
