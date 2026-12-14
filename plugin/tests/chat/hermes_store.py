from __future__ import annotations

import contextlib
import dataclasses
import pathlib
import types
from typing import TYPE_CHECKING

from apollo_plugin.chat import hermes_persistence, history

if TYPE_CHECKING:
    from collections.abc import Generator, Sequence


@dataclasses.dataclass
class Query:
    sources: tuple[str, ...] = ()
    session_key: str | None = None
    include_archived: bool = False
    include_hidden: bool = False
    include_children: bool = False
    project_compression_tips: bool = True


@dataclasses.dataclass
class Window:
    limit: int = 100
    offset: int = 0


@dataclasses.dataclass
class Session:
    session_id: str
    source: str = "apollo"
    chat_id: str | None = None
    thread_id: str | None = None
    session_key: str | None = None
    parent_session_id: str | None = None
    end_reason: str | None = None
    started_at: float = 1_700_000_000.0
    hidden: bool = False
    archived: bool = False
    title: str | None = None
    title_source: str | None = None


@dataclasses.dataclass
class Entry:
    session: Session
    last_active: float | None = None


@dataclasses.dataclass
class Row:
    id: int
    role: str
    content: object
    timestamp: float = 1_700_000_001.0
    visibility: history.RowVisibility = history.RowVisibility.ACTIVE
    message_uid: str | None = None
    platform_message_id: str | None = None
    compressed_summary: bool = False
    display_kind: str | None = None
    display_metadata: dict[str, object] | None = None
    tool_calls: object = None
    tool_call_id: str | None = None
    tool_call_uid: str | None = None
    tool_call_uids: object = None
    tool_name: str | None = None
    reasoning: str | None = None
    reasoning_content: str | None = None
    reasoning_details: object = None
    codex_reasoning_items: object = None


@dataclasses.dataclass(frozen=True)
class TranscriptRead:
    view: object = None
    after_id: int | None = None
    limit: int | None = None
    latest: bool = False


class Sessions:
    def __init__(
        self,
        entries: Sequence[Entry],
        *,
        by_key: dict[str, Sequence[Session]] | None = None,
        by_id: dict[str, Session] | None = None,
    ) -> None:
        self._entries = tuple(entries)
        self._by_key = dict(by_key) if by_key is not None else {}
        self._by_id = dict(by_id) if by_id is not None else {}

    def list_gateway_sessions(
        self,
        *,
        platform: str | None = None,
        active_only: bool = True,
    ) -> Sequence[Entry]:
        del active_only
        if platform is None:
            return self._entries
        return tuple(
            entry
            for entry in self._entries
            if entry.session.source.lower() == platform.lower()
        )

    def list_sessions(
        self,
        query: object,
        *,
        window: object = None,
        include_preview: bool = True,
    ) -> Sequence[Entry]:
        del include_preview
        session_key = getattr(query, "session_key", None)
        if not isinstance(session_key, str):
            return ()
        all_rows = list(self._by_key.get(session_key, ()))
        offset = int(getattr(window, "offset", 0) or 0)
        limit = int(getattr(window, "limit", len(all_rows)) or len(all_rows))
        return tuple(Entry(row) for row in all_rows[offset : offset + limit])

    def get(self, session_id: str) -> Session | None:
        return self._by_id.get(session_id)


class Messages:
    def __init__(self, rows_by_session: dict[str, Sequence[Row]]) -> None:
        self._rows_by_session = dict(rows_by_session)
        self.read_calls: list[tuple[object, tuple[object, ...]]] = []
        self.snapshot_entered = 0

    @contextlib.contextmanager
    def read_snapshot(self) -> Generator[object, None, None]:
        self.snapshot_entered += 1
        yield object()

    def read_transcript(
        self,
        session_id: object,
        *args: object,
    ) -> Sequence[Row]:
        self.read_calls.append((session_id, args))
        if not isinstance(session_id, str):
            return ()
        rows = self._rows_by_session.get(session_id, ())
        if args and isinstance(args[0], TranscriptRead):
            query = args[0]
            if query.after_id is not None:
                return tuple(row for row in rows if row.id > query.after_id)
            if query.latest and query.limit is not None:
                return rows[-query.limit :]
        return rows


class Handle:
    def __init__(
        self,
        sessions_repo: Sessions,
        messages_repo: Messages,
    ) -> None:
        self._sessions = sessions_repo
        self._messages = messages_repo

    @property
    def sessions(self) -> Sessions:
        return self._sessions

    @property
    def messages(self) -> Messages:
        return self._messages


def opener(
    handle: Handle,
) -> hermes_persistence.PersistenceOpener:
    @contextlib.contextmanager
    def _open(
        path: pathlib.Path,
    ) -> Generator[hermes_persistence.PersistenceHandle, None, None]:
        del path
        yield handle

    return _open


def persistence(
    open_store: hermes_persistence.PersistenceOpener,
    *,
    media: pathlib.Path | None = None,
) -> hermes_persistence.Persistence:
    return hermes_persistence.Persistence(
        reader=open_store,
        writer=open_store,
        queries=hermes_persistence.Queries(
            transcript=TranscriptRead,
            all_rows=TranscriptRead(view="all"),
            session_query=Query,
            session_window=Window,
        ),
        media_root=lambda: media if media is not None else pathlib.Path("media"),
        new_message=types.SimpleNamespace,
    )
