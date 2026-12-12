from __future__ import annotations

import collections
import importlib
import threading
from typing import TYPE_CHECKING, Protocol

from apollo_plugin import config as plugin_config

if TYPE_CHECKING:
    import asyncio
    from collections.abc import Callable

DEFAULT_SESSION_CACHE_CAPACITY = 256
_TEXT_DELTA_KIND = "text"


class StreamDeltaSink(Protocol):
    def on_stream_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
    ) -> None: ...


class SessionConversationResolver(Protocol):
    def resolve_conversation_id(self, session_id: str) -> str | None: ...


def read_hermes_session_env(name: str) -> str | None:
    try:
        module = importlib.import_module("gateway.session_context")
    except ImportError:
        return None
    getter = getattr(module, "get_session_env", None)
    if not callable(getter):
        return None
    raw = getter(name, "")
    return raw if isinstance(raw, str) and raw else None


class StreamDeltaBridge:
    def __init__(
        self,
        *,
        session_resolver: SessionConversationResolver | None = None,
        session_env_reader: Callable[[str], str | None] = read_hermes_session_env,
        cache_capacity: int = DEFAULT_SESSION_CACHE_CAPACITY,
    ) -> None:
        self._session_resolver = session_resolver
        self._session_env_reader = session_env_reader
        self._cache_capacity = max(1, cache_capacity)
        self._lock = threading.Lock()
        self._binding: tuple[asyncio.AbstractEventLoop, StreamDeltaSink] | None = None
        self._session_cache: collections.OrderedDict[str, str] = (
            collections.OrderedDict()
        )

    def bind(
        self,
        loop: asyncio.AbstractEventLoop,
        sink: StreamDeltaSink,
    ) -> None:
        with self._lock:
            self._binding = (loop, sink)

    def unbind(self, sink: StreamDeltaSink) -> None:
        with self._lock:
            if self._binding is not None and self._binding[1] is sink:
                self._binding = None

    def handle_stream_delta(self, **payload: object) -> None:
        if not _is_apollo_text_delta(payload):
            return
        delta = payload.get("delta")
        if not isinstance(delta, str) or not delta:
            return

        conversation_id = self._resolve_conversation_id(payload.get("session_id"))
        if conversation_id is None:
            return

        raw_turn_id = payload.get("turn_id")
        turn_id = raw_turn_id if isinstance(raw_turn_id, str) and raw_turn_id else None

        with self._lock:
            binding = self._binding
        if binding is None:
            return

        loop, sink = binding
        if loop.is_closed():
            return
        try:
            loop.call_soon_threadsafe(
                _dispatch_delta,
                sink,
                conversation_id,
                delta,
                turn_id,
            )
        except RuntimeError:
            return

    def _resolve_conversation_id(self, raw_session_id: object) -> str | None:
        session_id = (
            raw_session_id
            if isinstance(raw_session_id, str) and raw_session_id
            else None
        )
        from_context = self._read_conversation_from_context()
        if from_context is not None:
            if session_id is not None:
                self._remember_session(session_id, from_context)
            return from_context

        if session_id is None:
            return None

        cached = self._lookup_cached_session(session_id)
        if cached is not None:
            return cached

        if self._session_resolver is None:
            return None
        resolved = self._session_resolver.resolve_conversation_id(session_id)
        if resolved is not None:
            self._remember_session(session_id, resolved)
        return resolved

    def _read_conversation_from_context(self) -> str | None:
        platform = self._session_env_reader("HERMES_SESSION_PLATFORM")
        if platform is not None and platform.lower() != plugin_config.PLUGIN_NAME:
            return None
        chat_id = self._session_env_reader("HERMES_SESSION_CHAT_ID")
        if chat_id is not None:
            return chat_id
        return self._session_env_reader("HERMES_SESSION_THREAD_ID")

    def _lookup_cached_session(self, session_id: str) -> str | None:
        with self._lock:
            cached = self._session_cache.get(session_id)
            if cached is not None:
                self._session_cache.move_to_end(session_id)
            return cached

    def _remember_session(self, session_id: str, conversation_id: str) -> None:
        with self._lock:
            self._session_cache[session_id] = conversation_id
            self._session_cache.move_to_end(session_id)
            while len(self._session_cache) > self._cache_capacity:
                self._session_cache.popitem(last=False)


def _is_apollo_text_delta(payload: dict[str, object]) -> bool:
    surface = payload.get("surface")
    if not isinstance(surface, str) or surface.lower() != plugin_config.PLUGIN_NAME:
        return False
    kind = payload.get("kind")
    return kind is None or kind == _TEXT_DELTA_KIND


def _dispatch_delta(
    sink: StreamDeltaSink,
    conversation_id: str,
    delta: str,
    turn_id: str | None,
) -> None:
    sink.on_stream_delta(conversation_id, delta, turn_id=turn_id)
