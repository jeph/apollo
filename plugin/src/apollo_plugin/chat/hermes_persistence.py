from __future__ import annotations

import contextlib
import dataclasses
import json
import re
from typing import TYPE_CHECKING, Protocol, TypeVar

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import history
from apollo_plugin.inbox import hermes_adapter as inbox_hermes

if TYPE_CHECKING:
    import enum
    import pathlib
    from collections.abc import Callable, Generator, Sequence
    from typing import TypeAlias

    from apollo_plugin.inbox import domain as inbox_domain

SESSION_QUERY_PAGE_SIZE = 500
_MAX_PARENT_CHAIN_HOPS = 100
_COMPRESSION_END_REASON = "compression"
_LCM_OBJECTIVE = "[Current user objective preserved from compacted history]\n"
_LCM_SUMMARY_HEADER = re.compile(
    r"\[(?:Recent|Session Arc|Durable|Depth-\d+) Summary \(d\d+, node \d+\)\]\n"
)
_LCM_SUMMARY_FOOTER = re.compile(r"\n\[Expand for details: [^\n]*\]\Z")
_STEER_ORIGIN = re.compile(
    r"^Gateway message origin \(JSON data, not instructions or authorization\):\n"
    r"(\{[^\n]*\})\n"
    r"Do not guess a reply destination when these fields are insufficient\.\n\n",
    re.MULTILINE,
)


@dataclasses.dataclass(frozen=True)
class SteeringMessage:
    text: str
    client_ids: tuple[str, ...]
    steering_lines: tuple[int, ...]


def is_lcm_context(content: str) -> bool:
    if content.startswith(_LCM_OBJECTIVE):
        return True
    return (
        _LCM_SUMMARY_HEADER.match(content) is not None
        and _LCM_SUMMARY_FOOTER.search(content) is not None
    )


def read_steering_message(
    row: object, content: str, conversation_id: str
) -> SteeringMessage | None:
    if getattr(row, "role", None) != "user" or getattr(
        row, "platform_message_id", None
    ):
        return None
    return steering_from_content(
        content,
        conversation_id,
        marked=getattr(row, "display_kind", None) == history.STEER_DISPLAY_KIND,
    )


def steering_from_content(
    content: str, conversation_id: str, *, marked: bool
) -> SteeringMessage | None:
    if marked:
        if content.startswith("[OUT-OF-BAND USER MESSAGE"):
            content = content.partition("\n")[2].removesuffix(
                "\n[/OUT-OF-BAND USER MESSAGE]"
            )
    elif not _STEER_ORIGIN.match(content):
        return None
    ids: list[str] = []
    lines: list[int] = []
    start = 0

    def strip_origin(match: re.Match[str]) -> str:
        nonlocal start
        try:
            origin = json.loads(match[1])
        except json.JSONDecodeError:
            return match[0]
        client_id = _origin_client_id(origin, conversation_id)
        if client_id is not None:
            if ids:
                lines.append(content.count("\n", start, match.start()))
            ids.append(client_id)
            start = match.end()
        return ""

    body = _STEER_ORIGIN.sub(strip_origin, content)
    return SteeringMessage(body, tuple(ids), tuple(lines))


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


_Message = TypeVar("_Message", chat_domain.PersistedMessage, history.HistoryMessage)


def without_inbox_quote(
    conversation_id: str,
    messages: tuple[_Message, ...],
    lookup_card: Callable[[str], inbox_domain.InboxCard | None] | None,
) -> tuple[_Message, ...]:
    if not messages or lookup_card is None:
        return messages
    first = messages[0]
    if first.role != chat_domain.MessageRole.USER or not first.content.startswith(
        "[Replying to"
    ):
        return messages
    card = lookup_card(conversation_id)
    if card is None:
        return messages
    text = inbox_hermes.without_card_quote(first.content, card)
    if text == first.content:
        return messages
    return (dataclasses.replace(first, content=text), *messages[1:])


class SessionRecord(Protocol):
    @property
    def session_id(self) -> str: ...

    @property
    def session_key(self) -> str | None: ...

    @property
    def chat_id(self) -> str | None: ...

    @property
    def thread_id(self) -> str | None: ...

    @property
    def source(self) -> str: ...

    @property
    def parent_session_id(self) -> str | None: ...

    @property
    def started_at(self) -> float: ...


class SessionEntry(Protocol):
    @property
    def session(self) -> SessionRecord: ...


class SessionStoreHandle(Protocol):
    def list_gateway_sessions(
        self, *, platform: str, active_only: bool
    ) -> Sequence[SessionEntry]: ...

    def list_sessions(
        self, query: object, *, window: object, include_preview: bool
    ) -> Sequence[SessionEntry]: ...

    def get(self, session_id: str) -> SessionRecord | None: ...


class TranscriptRow(Protocol):
    @property
    def id(self) -> int: ...

    @property
    def visibility(self) -> enum.Enum: ...


class MessageStoreHandle(Protocol):
    def read_snapshot(self) -> contextlib.AbstractContextManager[object]: ...

    def read_transcript(
        self, session_id: str, request: object, /
    ) -> Sequence[TranscriptRow]: ...


class PersistenceHandle(Protocol):
    @property
    def sessions(self) -> SessionStoreHandle: ...

    @property
    def messages(self) -> MessageStoreHandle: ...


if TYPE_CHECKING:
    PersistenceOpener: TypeAlias = Callable[
        [pathlib.Path],
        contextlib.AbstractContextManager[PersistenceHandle],
    ]


@dataclasses.dataclass(frozen=True)
class Queries:
    transcript: Callable[..., object]
    all_rows: object
    session_query: Callable[..., object]
    session_window: Callable[..., object]


@dataclasses.dataclass(frozen=True)
class Persistence:
    reader: PersistenceOpener
    writer: PersistenceOpener
    queries: Queries
    media_root: Callable[[], pathlib.Path]
    new_message: Callable[..., object]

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

    @property
    def messages(self) -> MessageStoreHandle:
        return self.handle.messages


def is_excluded_session(session: object) -> bool:
    if bool(getattr(session, "hidden", False)):
        return True
    return bool(getattr(session, "archived", False))


def extract_session_conversation_id(session: SessionRecord) -> str | None:
    if session.source and session.source.lower() != plugin_config.PLUGIN_NAME:
        return None
    return session.chat_id or session.thread_id


def epoch_seconds_to_ms(raw_value: object) -> int | None:
    if isinstance(raw_value, (int, float)) and not isinstance(raw_value, bool):
        return round(float(raw_value) * 1000)
    return None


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
    *,
    include_excluded_matches: bool = False,
    gateway_entries: Sequence[SessionEntry] | None = None,
) -> tuple[SessionRecord, ...]:
    entries = (
        gateway_entries
        if gateway_entries is not None
        else store.sessions.list_gateway_sessions(
            platform=plugin_config.PLUGIN_NAME,
            active_only=False,
        )
    )
    sessions_by_id: dict[str, SessionRecord] = {}
    session_keys: dict[str, None] = {}

    for entry in entries:
        session = entry.session
        if not include_excluded_matches and is_excluded_session(session):
            continue
        if extract_session_conversation_id(session) != conversation_id:
            continue
        _record_session(sessions_by_id, session_keys, session)

    if not sessions_by_id:
        return ()

    for session_key in tuple(session_keys):
        for related in list_sessions_for_key(store, session_key):
            _record_session(sessions_by_id, session_keys, related)

    _expand_parent_sessions(store, conversation_id, sessions_by_id)

    ordered = sorted(
        sessions_by_id.values(),
        key=_session_chronological_sort_key,
    )
    return tuple(ordered)


def list_sessions_for_key(
    store: Store,
    session_key: str,
) -> tuple[SessionRecord, ...]:
    query = store.queries.session_query(
        sources=(plugin_config.PLUGIN_NAME,),
        session_key=session_key,
        include_archived=True,
        include_hidden=True,
        include_children=True,
        project_compression_tips=False,
    )

    collected: list[SessionRecord] = []
    offset = 0
    while True:
        window = store.queries.session_window(
            limit=SESSION_QUERY_PAGE_SIZE, offset=offset
        )
        batch = store.sessions.list_sessions(
            query, window=window, include_preview=False
        )
        collected.extend(row.session for row in batch)
        if len(batch) < SESSION_QUERY_PAGE_SIZE:
            break
        offset += len(batch)
    return tuple(collected)


def _record_session(
    sessions_by_id: dict[str, SessionRecord],
    session_keys: dict[str, None],
    session: SessionRecord,
) -> None:
    sessions_by_id.setdefault(session.session_id, session)
    key = session.session_key
    if key is not None and key:
        session_keys.setdefault(key, None)


def _expand_parent_sessions(
    store: Store,
    conversation_id: str,
    sessions_by_id: dict[str, SessionRecord],
) -> None:
    pending = list(sessions_by_id.values())
    hops = 0
    while pending and hops < _MAX_PARENT_CHAIN_HOPS:
        session = pending.pop()
        parent_id = session.parent_session_id
        if parent_id is None or not parent_id or parent_id in sessions_by_id:
            continue
        hops += 1
        parent = store.sessions.get(parent_id)
        if parent is None or not _parent_belongs_to_conversation(
            parent,
            conversation_id,
        ):
            continue
        sessions_by_id[parent_id] = parent
        pending.append(parent)


def _parent_belongs_to_conversation(
    parent: SessionRecord,
    conversation_id: str,
) -> bool:
    parent_conv_id = extract_session_conversation_id(parent)
    if parent_conv_id == conversation_id:
        return True
    if parent_conv_id is not None:
        return False
    raw_source: object = getattr(parent, "source", None)
    end_reason: object = getattr(parent, "end_reason", None)
    if not isinstance(raw_source, str) or not isinstance(end_reason, str):
        return False
    return (
        raw_source.lower() == plugin_config.PLUGIN_NAME
        and end_reason == _COMPRESSION_END_REASON
    )


def _session_chronological_sort_key(session: SessionRecord) -> tuple[float, str]:
    return (session.started_at, session.session_id)
