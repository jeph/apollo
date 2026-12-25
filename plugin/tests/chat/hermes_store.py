from __future__ import annotations

import contextlib
import dataclasses
import enum
import pathlib
from typing import TYPE_CHECKING

from apollo_plugin.chat import hermes_persistence

if TYPE_CHECKING:
    from collections.abc import Sequence


@dataclasses.dataclass
class Query:
    sources: tuple[str, ...]
    session_key: str
    include_archived: bool
    include_hidden: bool
    include_children: bool
    project_compression_tips: bool


@dataclasses.dataclass
class Window:
    limit: int
    offset: int


class TitleSource(enum.StrEnum):
    DERIVED = "derived"
    LLM = "llm"
    USER = "user"


@dataclasses.dataclass
class Session:
    session_id: str
    source: str = "apollo"
    chat_id: str | None = None
    session_key: str | None = None
    started_at: float = 1_700_000_000.0
    hidden: bool = False
    archived: bool = False
    title: str | None = None
    title_source: TitleSource | None = None


@dataclasses.dataclass
class Entry:
    session: Session
    last_active: float | None = None


@dataclasses.dataclass(frozen=True)
class DeleteOutcome:
    removed_ids: tuple[str, ...]
    skipped_guarded: tuple[str, ...]


@dataclasses.dataclass(frozen=True)
class Admission:
    status: str


class Sessions:
    def __init__(
        self, entries: Sequence[Entry], *, related: Sequence[Session] = ()
    ) -> None:
        self._entries = tuple(entries)
        self._records = {entry.session.session_id: entry.session for entry in entries}
        self._records.update((row.session_id, row) for row in related)
        self.rename_error: Exception | None = None
        self.delete_error: Exception | None = None
        self.guarded: set[str] = set()
        self.admissions: dict[str, tuple[Admission, ...]] = {}
        self.delete_calls: list[tuple[tuple[str, ...], bool, bool, str]] = []

    def list_gateway_sessions(
        self, *, platform: str, active_only: bool
    ) -> Sequence[Entry]:
        del active_only
        return tuple(
            entry
            for entry in self._entries
            if entry.session.source.lower() == platform
            and entry.session.session_id in self._records
        )

    def list_sessions(
        self, query: object, *, window: object, include_preview: bool
    ) -> Sequence[Entry]:
        del include_preview
        assert isinstance(query, Query)
        assert isinstance(window, Window)
        rows = [
            Entry(record)
            for record in self._records.values()
            if record.session_key == query.session_key
            and record.source in query.sources
        ]
        return rows[window.offset : window.offset + window.limit]

    def get(self, session_id: str) -> Session | None:
        return self._records.get(session_id)

    def set_title(self, session_id: str, title: str) -> None:
        if self.rename_error is not None:
            raise self.rename_error
        session = self._records[session_id]
        session.title = title
        session.title_source = TitleSource.USER

    def delete_many(
        self,
        session_ids: Sequence[str],
        *,
        skip_guarded: bool,
        include_compression_chain: bool,
        media_root: str,
    ) -> DeleteOutcome:
        if self.delete_error is not None:
            raise self.delete_error
        self.delete_calls.append(
            (tuple(session_ids), skip_guarded, include_compression_chain, media_root)
        )
        existing = [each for each in session_ids if each in self._records]
        skipped = self.guarded.union(self.admissions).intersection(existing)
        removed = tuple(each for each in existing if each not in skipped)
        for session_id in removed:
            del self._records[session_id]
        return DeleteOutcome(
            removed_ids=removed,
            skipped_guarded=tuple(sorted(skipped)),
        )


@dataclasses.dataclass(frozen=True)
class _Admissions:
    sessions: Sessions

    def list(self, *, session_id: str) -> tuple[Admission, ...]:
        return self.sessions.admissions.get(session_id, ())


@dataclasses.dataclass(frozen=True)
class _Scope:
    profile_dir: pathlib.Path


@dataclasses.dataclass(frozen=True)
class _Handle:
    sessions: Sessions
    scope: _Scope
    admissions: _Admissions


def persistence(
    sessions: Sessions, *, media: pathlib.Path | None = None
) -> hermes_persistence.Persistence:
    def open_store(
        path: pathlib.Path,
    ) -> contextlib.AbstractContextManager[hermes_persistence.PersistenceHandle]:
        return contextlib.nullcontext(
            _Handle(sessions, _Scope(path), _Admissions(sessions))
        )

    return hermes_persistence.Persistence(
        reader=open_store,
        writer=open_store,
        queries=hermes_persistence.Queries(session_query=Query, session_window=Window),
        media_root=lambda: media if media is not None else pathlib.Path("media"),
    )
