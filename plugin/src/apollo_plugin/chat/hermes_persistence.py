from __future__ import annotations

import contextlib
import importlib
from typing import TYPE_CHECKING, Protocol, cast

from apollo_plugin import config as plugin_config

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Generator, Sequence
    from typing import TypeAlias

HERMES_STATE_DB_FILENAME = "state.db"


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
