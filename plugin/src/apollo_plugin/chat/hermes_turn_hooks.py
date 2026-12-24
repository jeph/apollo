from __future__ import annotations

import collections
import contextvars
import dataclasses
import importlib
import threading
from collections.abc import Mapping
from typing import TYPE_CHECKING, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import activity, hermes_persistence
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.phone import tool_result as phone_result
from apollo_plugin.screen import tool_result as screen_result

if TYPE_CHECKING:
    import asyncio
    from collections.abc import Callable

DEFAULT_SESSION_CACHE_CAPACITY = 256
_TEXT_DELTA_KIND = "text"
_REASONING_DELTA_KIND = "reasoning"
_HERMES_TOOL_STATUS_ERROR = "error"
_DIRECT_TURN = contextvars.ContextVar[str | None]("apollo_direct_turn", default=None)
_TURN_CALLBACK = "_stream_callback"


class TurnHookSink(Protocol):
    def on_guidance_injected(
        self, conversation_id: str, client_ids: tuple[str, ...], *, turn_id: str | None
    ) -> None: ...

    def on_stream_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
    ) -> None: ...

    def on_reasoning_delta(
        self,
        conversation_id: str,
        delta: str,
        *,
        turn_id: str | None = None,
        iteration: int | None = None,
    ) -> None: ...

    def on_stream_end(
        self,
        conversation_id: str,
        *,
        finished: bool,
        error: str | None = None,
        turn_id: str | None = None,
        iteration: int | None = None,
    ) -> None: ...

    def on_api_request_error(
        self,
        conversation_id: str,
        failure: chat_domain.TurnFailure,
    ) -> None: ...

    def on_api_request_succeeded(
        self,
        conversation_id: str,
        *,
        turn_id: str | None = None,
        api_call_count: int | None = None,
    ) -> None: ...

    def on_interim_message(
        self,
        conversation_id: str,
        text: str,
        *,
        turn_id: str | None = None,
    ) -> None: ...

    def on_tool_start(
        self,
        conversation_id: str,
        tool_start: activity.ToolStartInput,
    ) -> None: ...

    def on_tool_finish(
        self,
        conversation_id: str,
        tool_finish: activity.ToolFinishInput,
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


class TurnHookHost(Protocol):
    @property
    def turn_hook_bridge(self) -> HermesTurnHookBridge: ...


class LiveTurnHooks:
    def __init__(self, bridge: HermesTurnHookBridge) -> None:
        self._bridge = bridge

    def attach(self, _native: object, adapter: TurnHookHost) -> None:
        self._bridge = adapter.turn_hook_bridge

    def forward(self, handler: Callable[..., None]) -> Callable[..., None]:
        def _forward(**payload: object) -> None:
            handler(self._bridge, **payload)

        return _forward


class HermesTurnHookBridge:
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
        self._running_agent: Callable[[str], object | None] | None = None
        self._binding: tuple[asyncio.AbstractEventLoop, TurnHookSink] | None = None
        self._session_cache: collections.OrderedDict[str, str] = (
            collections.OrderedDict()
        )

    def bind(
        self,
        loop: asyncio.AbstractEventLoop,
        sink: TurnHookSink,
        *,
        running_agent: Callable[[str], object | None] | None = None,
    ) -> None:
        with self._lock:
            self._binding = (loop, sink)
            self._running_agent = running_agent

    def unbind(self, sink: TurnHookSink) -> None:
        with self._lock:
            if self._binding is not None and self._binding[1] is sink:
                self._binding = None
                self._running_agent = None

    def handle_stream_delta(self, **payload: object) -> None:
        if not _is_apollo_surface(payload.get("surface")):
            return
        kind = payload.get("kind")
        if kind == _REASONING_DELTA_KIND:
            self._handle_reasoning_delta(payload)
        elif kind is None or kind == _TEXT_DELTA_KIND:
            self._handle_text_delta(payload)

    def _handle_reasoning_delta(self, payload: Mapping[str, object]) -> None:
        delta = payload.get("delta")
        if not isinstance(delta, str) or not delta:
            return
        conversation_id = self._resolve_conversation_id(payload.get("session_id"))
        if conversation_id is None:
            return
        self._dispatch(
            _dispatch_reasoning_delta,
            conversation_id,
            delta,
            _extract_non_empty_str(payload.get("turn_id")),
            _extract_positive_int(payload.get("iteration")),
        )

    def _handle_text_delta(self, payload: Mapping[str, object]) -> None:
        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        if turn_id is not None and _DIRECT_TURN.get() == turn_id:
            return
        delta = payload.get("delta")
        if not isinstance(delta, str) or not delta:
            return

        conversation_id = self._resolve_conversation_id(payload.get("session_id"))
        if conversation_id is None:
            return

        self._dispatch(
            _dispatch_delta,
            conversation_id,
            delta,
            turn_id,
        )

    def handle_stream_end(self, **payload: object) -> None:
        if not _is_apollo_surface(payload.get("surface")):
            return
        error = _extract_non_empty_str(payload.get("error"))
        raw_finished = payload.get("finished")
        if isinstance(raw_finished, bool):
            finished = raw_finished
        elif error is not None:
            finished = False
        else:
            return

        conversation_id = self._resolve_conversation_id(payload.get("session_id"))
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        iteration = _extract_positive_int(payload.get("iteration"))
        event = _StreamEndArgs(
            conversation_id=conversation_id,
            finished=finished,
            error=error,
            turn_id=turn_id,
            iteration=iteration,
        )
        self._dispatch(_dispatch_stream_end, event)

    def handle_api_request_error(self, **payload: object) -> None:
        conversation_id = self._api_conversation_id(payload)
        if conversation_id is None:
            return

        reason = _extract_non_empty_str(payload.get("reason"))
        status_code = _extract_optional_int(payload.get("status_code"))
        raw_retryable = payload.get("retryable")
        retryable = raw_retryable if isinstance(raw_retryable, bool) else None
        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        api_call_count = _extract_positive_int(payload.get("api_call_count"))
        message = _format_api_error_message(
            error_obj=payload.get("error"),
            reason=reason,
            status_code=status_code,
        )
        failure = chat_domain.TurnFailure(
            source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
            message=message,
            reason=reason,
            status_code=status_code,
            retryable=retryable,
            turn_id=turn_id,
            api_call_count=api_call_count,
        )
        self._dispatch(
            _dispatch_api_request_error,
            conversation_id,
            failure,
        )

    def _connect_stream(self, conversation_id: str, turn_id: str) -> None:
        with self._lock:
            lookup = self._running_agent
            binding = self._binding
        if lookup is None or binding is None:
            return
        key = self._session_env_reader("HERMES_SESSION_KEY")
        if key is None:
            return
        agent = lookup(key)
        if agent is None or getattr(agent, "_current_turn_id", None) != turn_id:
            return
        if getattr(agent, _TURN_CALLBACK, ...) is not None:
            return
        loop, sink = binding

        # Hermes strips leading newlines from every chunk until a delivery
        # callback accepts text. Its queued observer inherits the sender context.
        def deliver(text: str | None) -> None:
            if text is not None and text:
                loop.call_soon_threadsafe(
                    _dispatch_delta, sink, conversation_id, text, turn_id
                )
                _DIRECT_TURN.set(turn_id)

        setattr(agent, _TURN_CALLBACK, deliver)

    def handle_pre_api_request(self, **payload: object) -> None:
        conversation_id = self._api_conversation_id(payload)
        if conversation_id is None:
            return
        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        if turn_id is not None:
            self._connect_stream(conversation_id, turn_id)
        rows = payload.get("conversation_history")
        if not isinstance(rows, list):
            return
        for row in reversed(rows):
            if not isinstance(row, Mapping) or row.get("role") != "user":
                continue
            content = hermes_persistence.extract_text_content(row.get("content"))
            steer = hermes_persistence.steering_from_content(
                content,
                conversation_id,
                marked=row.get("display_kind") == hermes_persistence.STEER_DISPLAY_KIND,
            )
            self._dispatch(
                _dispatch_guidance,
                conversation_id,
                steer.client_ids if steer else (),
                turn_id,
            )
            return

    def handle_post_api_request(self, **payload: object) -> None:
        conversation_id = self._api_conversation_id(payload)
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        api_call_count = _extract_positive_int(payload.get("api_call_count"))
        self._dispatch(
            _dispatch_api_request_succeeded,
            conversation_id,
            turn_id,
            api_call_count,
        )

    def handle_interim_message(self, **payload: object) -> None:
        if not _is_apollo_surface(payload.get("surface")):
            return
        text = payload.get("text")
        if not isinstance(text, str) or not text.strip():
            return

        conversation_id = self._resolve_conversation_id(payload.get("session_id"))
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        self._dispatch(_dispatch_interim_message, conversation_id, text, turn_id)

    def handle_tool_start(self, **payload: object) -> None:
        conversation_id = self._resolve_tool_conversation_id(payload.get("session_id"))
        if conversation_id is None:
            return
        tool_name = _extract_non_empty_str(payload.get("tool_name"))
        if tool_name is None:
            return

        tool_start = activity.ToolStartInput(
            tool_name=tool_name,
            tool_call_id=_extract_non_empty_str(payload.get("tool_call_id")),
            arguments=activity.serialize_tool_payload(payload.get("args")),
            turn_id=_extract_non_empty_str(payload.get("turn_id")),
        )
        self._dispatch(_dispatch_tool_start, conversation_id, tool_start)

    def handle_post_tool_call(self, **payload: object) -> None:
        conversation_id = self._resolve_tool_conversation_id(payload.get("session_id"))
        if conversation_id is None:
            return
        tool_name = _extract_non_empty_str(payload.get("tool_name"))
        if tool_name is None:
            return

        raw_status = _extract_non_empty_str(payload.get("status"))
        error_message = _extract_non_empty_str(payload.get("error_message"))
        error_type = _extract_non_empty_str(payload.get("error_type"))
        failed = (
            raw_status.lower() == _HERMES_TOOL_STATUS_ERROR
            if raw_status is not None
            else error_message is not None or error_type is not None
        )
        tool_finish = activity.ToolFinishInput(
            tool_name=tool_name,
            tool_call_id=_extract_non_empty_str(payload.get("tool_call_id")),
            arguments=activity.serialize_tool_payload(payload.get("args")),
            result=activity.serialize_tool_payload(
                _step_result(tool_name, payload.get("result"))
            ),
            duration_ms=_extract_non_negative_int(payload.get("duration_ms")),
            failed=failed,
            error=(error_message or error_type) if failed else None,
            turn_id=_extract_non_empty_str(payload.get("turn_id")),
        )
        self._dispatch(_dispatch_tool_finish, conversation_id, tool_finish)

    def _dispatch(
        self,
        callback: Callable[..., None],
        *args: object,
    ) -> None:
        with self._lock:
            binding = self._binding
        if binding is None:
            return

        loop, sink = binding
        if loop.is_closed():
            return
        try:
            loop.call_soon_threadsafe(callback, sink, *args)
        except RuntimeError:
            return

    def _api_conversation_id(self, payload: Mapping[str, object]) -> str | None:
        platform = _extract_non_empty_str(payload.get("platform"))
        if platform is None:
            platform = self._session_env_reader("HERMES_SESSION_PLATFORM")
        if platform is None or platform.lower() != plugin_config.PLUGIN_NAME:
            return None
        return self._resolve_conversation_id(payload.get("session_id"))

    def _resolve_tool_conversation_id(self, raw_session_id: object) -> str | None:
        env_platform = self._session_env_reader("HERMES_SESSION_PLATFORM")
        if (
            env_platform is not None
            and env_platform.lower() != plugin_config.PLUGIN_NAME
        ):
            return None
        return self._resolve_conversation_id(
            raw_session_id,
            require_explicit_platform=True,
        )

    def _resolve_conversation_id(
        self,
        raw_session_id: object,
        *,
        require_explicit_platform: bool = False,
    ) -> str | None:
        session_id = _extract_non_empty_str(raw_session_id)
        from_context = self._read_conversation_from_context(
            require_explicit_platform=require_explicit_platform,
        )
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

    def _read_conversation_from_context(
        self,
        *,
        require_explicit_platform: bool = False,
    ) -> str | None:
        platform = self._session_env_reader("HERMES_SESSION_PLATFORM")
        if require_explicit_platform and platform is None:
            return None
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


def _is_apollo_surface(raw_surface: object) -> bool:
    return (
        isinstance(raw_surface, str)
        and raw_surface.lower() == plugin_config.PLUGIN_NAME
    )


def _step_result(tool_name: str, result: object) -> object:
    if isinstance(result, Mapping) and result.get("_multimodal") is True:
        result = result.get("text_summary") or hermes_persistence.extract_text_content(
            result.get("content")
        )
    if not isinstance(result, str):
        return result
    if tool_name == screen_result.TOOL_NAME:
        return screen_result.for_step(result)
    if tool_name in phone_result.TOOL_NAMES:
        return phone_result.for_step(result)
    return result


def _extract_non_empty_str(raw: object) -> str | None:
    if not isinstance(raw, str):
        return None
    stripped = raw.strip()
    return stripped or None


def _extract_optional_int(raw: object) -> int | None:
    if isinstance(raw, int) and not isinstance(raw, bool):
        return raw
    return None


def _extract_positive_int(raw: object) -> int | None:
    value = _extract_optional_int(raw)
    if value is None or value <= 0:
        return None
    return value


def _extract_non_negative_int(raw: object) -> int | None:
    value = _extract_optional_int(raw)
    if value is None or value < 0:
        return None
    return value


def _extract_error_text(error_obj: object) -> str | None:
    if isinstance(error_obj, str):
        return chat_domain.normalize_turn_error_message(error_obj)
    if not isinstance(error_obj, Mapping):
        return None
    for key in ("message", "type"):
        raw = error_obj.get(key)
        if not isinstance(raw, str):
            continue
        normalized = chat_domain.normalize_turn_error_message(raw)
        if normalized is not None:
            return normalized
    return None


def _format_api_error_message(
    *,
    error_obj: object,
    reason: str | None,
    status_code: int | None,
) -> str:
    extracted = _extract_error_text(error_obj)
    if extracted is not None:
        return extracted

    parts: list[str] = []
    if status_code is not None:
        parts.append(f"HTTP {status_code}")
    if reason is not None:
        parts.append(reason)
    if parts:
        return (
            chat_domain.normalize_turn_error_message(": ".join(parts))
            or chat_domain.DEFAULT_API_ERROR_MESSAGE
        )
    return chat_domain.DEFAULT_API_ERROR_MESSAGE


def _dispatch_guidance(
    sink: TurnHookSink,
    conversation_id: str,
    client_ids: tuple[str, ...],
    turn_id: str | None,
) -> None:
    sink.on_guidance_injected(conversation_id, client_ids, turn_id=turn_id)


def _dispatch_delta(
    sink: TurnHookSink,
    conversation_id: str,
    delta: str,
    turn_id: str | None,
) -> None:
    sink.on_stream_delta(conversation_id, delta, turn_id=turn_id)


def _dispatch_reasoning_delta(
    sink: TurnHookSink,
    conversation_id: str,
    delta: str,
    turn_id: str | None,
    iteration: int | None,
) -> None:
    sink.on_reasoning_delta(
        conversation_id, delta, turn_id=turn_id, iteration=iteration
    )


@dataclasses.dataclass(frozen=True)
class _StreamEndArgs:
    conversation_id: str
    finished: bool
    error: str | None
    turn_id: str | None
    iteration: int | None


def _dispatch_stream_end(
    sink: TurnHookSink,
    event: _StreamEndArgs,
) -> None:
    sink.on_stream_end(
        event.conversation_id,
        finished=event.finished,
        error=event.error,
        turn_id=event.turn_id,
        iteration=event.iteration,
    )


def _dispatch_api_request_error(
    sink: TurnHookSink,
    conversation_id: str,
    failure: chat_domain.TurnFailure,
) -> None:
    sink.on_api_request_error(conversation_id, failure)


def _dispatch_api_request_succeeded(
    sink: TurnHookSink,
    conversation_id: str,
    turn_id: str | None,
    api_call_count: int | None,
) -> None:
    sink.on_api_request_succeeded(
        conversation_id,
        turn_id=turn_id,
        api_call_count=api_call_count,
    )


def _dispatch_interim_message(
    sink: TurnHookSink,
    conversation_id: str,
    text: str,
    turn_id: str | None,
) -> None:
    sink.on_interim_message(conversation_id, text, turn_id=turn_id)


def _dispatch_tool_start(
    sink: TurnHookSink,
    conversation_id: str,
    tool_start: activity.ToolStartInput,
) -> None:
    sink.on_tool_start(conversation_id, tool_start)


def _dispatch_tool_finish(
    sink: TurnHookSink,
    conversation_id: str,
    tool_finish: activity.ToolFinishInput,
) -> None:
    sink.on_tool_finish(conversation_id, tool_finish)
