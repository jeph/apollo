from __future__ import annotations

import contextlib
import dataclasses
import importlib
import json
import re
from typing import TYPE_CHECKING, Any, Protocol, TypeVar, cast

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import history
from apollo_plugin.inbox import hermes_adapter as inbox_hermes

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Generator, Sequence
    from typing import TypeAlias

    from apollo_plugin.inbox import domain as inbox_domain

HERMES_STATE_DB_FILENAME = "state.db"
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


class SessionStoreHandle(Protocol):
    def list_gateway_sessions(
        self,
        *,
        platform: str | None = None,
        active_only: bool = True,
    ) -> Sequence[object]: ...


class MessageStoreHandle(Protocol):
    def read_transcript(
        self,
        session_id: object,
        *args: object,
    ) -> Sequence[object]: ...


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


def resolve_persistence_reader_opener(
    override: PersistenceOpener | None = None,
) -> PersistenceOpener | None:
    if override is not None:
        return override
    try:
        module = importlib.import_module("persistence_assembly")
    except ImportError:
        return None
    raw_opener = getattr(module, "open_persistence_reader", None)
    if not callable(raw_opener):
        return None

    def _open(
        path: pathlib.Path,
    ) -> contextlib.AbstractContextManager[PersistenceHandle]:
        return cast(
            "contextlib.AbstractContextManager[PersistenceHandle]",
            raw_opener(path),
        )

    return _open


def resolve_persistence_writer_opener(
    override: PersistenceOpener | None = None,
) -> PersistenceOpener | None:
    if override is not None:
        return override
    try:
        module = importlib.import_module("persistence_assembly")
    except ImportError:
        return None
    raw_open = getattr(module, "open_persistence", None)
    raw_scope = getattr(module, "profile_scope", None)
    if not callable(raw_open) or not callable(raw_scope):
        return None

    @contextlib.contextmanager
    def _open(path: pathlib.Path) -> Generator[PersistenceHandle, None, None]:
        scope = raw_scope(home=path)
        handle = raw_open(scope)
        with cast(
            "contextlib.AbstractContextManager[PersistenceHandle]",
            handle,
        ) as opened:
            yield opened

    return _open


def state_db_exists(hermes_home: pathlib.Path) -> bool:
    return (hermes_home / HERMES_STATE_DB_FILENAME).is_file()


def is_excluded_session(session: object) -> bool:
    if bool(getattr(session, "hidden", False)):
        return True
    return bool(getattr(session, "archived", False))


def extract_session_conversation_id(session: object) -> str | None:
    raw_source = getattr(session, "source", None)
    if (
        isinstance(raw_source, str)
        and raw_source
        and raw_source.lower() != plugin_config.PLUGIN_NAME
    ):
        return None
    chat_id = getattr(session, "chat_id", None)
    if isinstance(chat_id, str) and chat_id:
        return chat_id
    thread_id = getattr(session, "thread_id", None)
    if isinstance(thread_id, str) and thread_id:
        return thread_id
    return None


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


@contextlib.contextmanager
def enter_read_snapshot(
    store: PersistenceHandle,
) -> Generator[None, None, None]:
    read_snapshot = getattr(store.messages, "read_snapshot", None)
    if not callable(read_snapshot):
        yield
        return
    with cast("contextlib.AbstractContextManager[object]", read_snapshot()):
        yield


def collect_conversation_sessions(
    store: PersistenceHandle,
    conversation_id: str,
    *,
    include_excluded_matches: bool = False,
    gateway_entries: Sequence[object] | None = None,
) -> tuple[object, ...]:
    entries = (
        gateway_entries
        if gateway_entries is not None
        else store.sessions.list_gateway_sessions(
            platform=plugin_config.PLUGIN_NAME,
            active_only=False,
        )
    )
    sessions_by_id: dict[str, object] = {}
    session_keys: dict[str, None] = {}

    for entry in entries:
        session = getattr(entry, "session", entry)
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
    store: PersistenceHandle,
    session_key: str,
) -> tuple[object, ...]:
    list_sessions = getattr(store.sessions, "list_sessions", None)
    if not callable(list_sessions):
        return ()
    query_types = _load_session_query_types()
    if query_types is None:
        return ()
    session_query_cls, session_window_cls = query_types
    query = session_query_cls(
        sources=(plugin_config.PLUGIN_NAME,),
        session_key=session_key,
        include_archived=True,
        include_hidden=True,
        include_children=True,
        project_compression_tips=False,
    )

    collected: list[object] = []
    offset = 0
    while True:
        window = session_window_cls(limit=SESSION_QUERY_PAGE_SIZE, offset=offset)
        rows: Any = list_sessions(query, window=window, include_preview=False)
        batch = list(rows)
        collected.extend(getattr(row, "session", row) for row in batch)
        if len(batch) < SESSION_QUERY_PAGE_SIZE:
            break
        offset += len(batch)
    return tuple(collected)


def load_transcript_read_class() -> Callable[..., object] | None:
    try:
        module = importlib.import_module("persistence.conversation.messages")
    except ImportError:
        return None
    read_cls = getattr(module, "TranscriptRead", None)
    return read_cls if callable(read_cls) else None


def load_transcript_read_types() -> tuple[Callable[..., object], object] | None:
    read_cls = load_transcript_read_class()
    if read_cls is None:
        return None
    try:
        module = importlib.import_module("persistence.conversation.messages")
    except ImportError:
        return None
    view_enum = getattr(module, "TranscriptView", None)
    view_all = getattr(view_enum, "ALL", None) if view_enum is not None else None
    if view_all is not None:
        return read_cls, view_all
    return None


def read_session_all_rows(
    store: PersistenceHandle,
    session_id: str,
    *,
    after_id: int | None = None,
    transcript_read_factory: Callable[..., object] | None = None,
    transcript_view_all: object = None,
) -> Sequence[object]:
    read_cls = transcript_read_factory
    view_all = transcript_view_all
    if after_id is not None:
        read_cls = read_cls or load_transcript_read_class()
        if read_cls is not None:
            return store.messages.read_transcript(
                session_id, read_cls(after_id=after_id)
            )
    if read_cls is None or view_all is None:
        loaded = load_transcript_read_types()
        if loaded is not None:
            read_cls = read_cls or loaded[0]
            view_all = view_all if view_all is not None else loaded[1]

    if read_cls is not None and view_all is not None:
        return store.messages.read_transcript(
            session_id,
            read_cls(view=view_all),
        )
    return store.messages.read_transcript(session_id)


def _record_session(
    sessions_by_id: dict[str, object],
    session_keys: dict[str, None],
    session: object,
) -> None:
    session_id = getattr(session, "session_id", None)
    if isinstance(session_id, str) and session_id:
        sessions_by_id.setdefault(session_id, session)
    session_key = getattr(session, "session_key", None)
    if isinstance(session_key, str) and session_key:
        session_keys.setdefault(session_key, None)


def _expand_parent_sessions(
    store: PersistenceHandle,
    conversation_id: str,
    sessions_by_id: dict[str, object],
) -> None:
    get_session = getattr(store.sessions, "get", None)
    if not callable(get_session):
        return
    pending = list(sessions_by_id.values())
    hops = 0
    while pending and hops < _MAX_PARENT_CHAIN_HOPS:
        session = pending.pop()
        parent_id = getattr(session, "parent_session_id", None)
        if (
            not isinstance(parent_id, str)
            or not parent_id
            or parent_id in sessions_by_id
        ):
            continue
        hops += 1
        parent = get_session(parent_id)
        if parent is None or not _parent_belongs_to_conversation(
            parent,
            conversation_id,
        ):
            continue
        sessions_by_id[parent_id] = parent
        pending.append(parent)


def _parent_belongs_to_conversation(
    parent: object,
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


def _session_chronological_sort_key(session: object) -> tuple[float, str]:
    raw_started = getattr(session, "started_at", None)
    started_at = (
        float(raw_started)
        if isinstance(raw_started, (int, float)) and not isinstance(raw_started, bool)
        else 0.0
    )
    raw_id = getattr(session, "session_id", None)
    session_id = raw_id if isinstance(raw_id, str) else ""
    return (started_at, session_id)


def _load_session_query_types() -> tuple[Any, Any] | None:
    try:
        module = importlib.import_module("persistence.conversation.sessions")
    except ImportError:
        return None
    query_cls = getattr(module, "SessionQuery", None)
    window_cls = getattr(module, "SessionWindow", None)
    if callable(query_cls) and callable(window_cls):
        return query_cls, window_cls
    return None
