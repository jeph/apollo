from __future__ import annotations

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
from apollo_plugin.shared import hermes_tool

if TYPE_CHECKING:
    import asyncio
    from collections.abc import Callable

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


def read_hermes_session_env(name: str) -> str | None:
    context = importlib.import_module("gateway.session_context")
    return str(context.get_session_env(name, "")) or None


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
        session_env_reader: Callable[[str], str | None] = read_hermes_session_env,
    ) -> None:
        self._session_env_reader = session_env_reader
        self._lock = threading.Lock()
        self._running_agent: Callable[[str], object | None] | None = None
        self._binding: tuple[asyncio.AbstractEventLoop, TurnHookSink] | None = None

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
        elif kind == _TEXT_DELTA_KIND:
            self._handle_text_delta(payload)

    def _handle_reasoning_delta(self, payload: Mapping[str, object]) -> None:
        delta = payload.get("delta")
        if not isinstance(delta, str) or not delta:
            return
        conversation_id = self._conversation_id()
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

        conversation_id = self._conversation_id()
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
        conversation_id = self._conversation_id()
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        iteration = _extract_positive_int(payload.get("iteration"))
        event = _StreamEndArgs(
            conversation_id=conversation_id,
            finished=payload.get("finished") is True,
            error=_extract_non_empty_str(payload.get("error")),
            turn_id=turn_id,
            iteration=iteration,
        )
        self._dispatch(_dispatch_stream_end, event)

    def handle_api_request_error(
        self, *, error: Mapping[str, str], **payload: object
    ) -> None:
        conversation_id = self._api_conversation_id(payload)
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        api_call_count = _extract_positive_int(payload.get("api_call_count"))
        message = (
            chat_domain.normalize_turn_error_message(error["message"]) or error["type"]
        )
        failure = chat_domain.TurnFailure(
            source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
            message=message,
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

        conversation_id = self._conversation_id()
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        self._dispatch(_dispatch_interim_message, conversation_id, text, turn_id)

    def handle_tool_start(self, **payload: object) -> None:
        conversation_id = self._conversation_id()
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

    def handle_post_tool_call(self, *, duration_ms: int, **payload: object) -> None:
        conversation_id = self._conversation_id()
        if conversation_id is None:
            return
        tool_name = _extract_non_empty_str(payload.get("tool_name"))
        if tool_name is None:
            return

        error_message = _extract_non_empty_str(payload.get("error_message"))
        error_type = _extract_non_empty_str(payload.get("error_type"))
        failed = payload.get("status") == _HERMES_TOOL_STATUS_ERROR
        tool_finish = activity.ToolFinishInput(
            tool_name=tool_name,
            tool_call_id=_extract_non_empty_str(payload.get("tool_call_id")),
            arguments=activity.serialize_tool_payload(payload.get("args")),
            result=activity.serialize_tool_payload(
                _step_result(tool_name, payload.get("result"))
            ),
            duration_ms=max(0, duration_ms),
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
        if not _is_apollo_surface(payload.get("platform")):
            return None
        return self._conversation_id()

    def _conversation_id(self) -> str | None:
        return hermes_tool.apollo_conversation(self._session_env_reader)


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


def _extract_positive_int(raw: object) -> int | None:
    return raw if isinstance(raw, int) and raw > 0 else None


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
