from __future__ import annotations

import contextvars
import importlib
import json
import threading
from collections.abc import Mapping
from typing import TYPE_CHECKING, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.android_control import tool_result as android_result
from apollo_plugin.chat import activity, hermes_persistence
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.screen import tool_result as screen_result
from apollo_plugin.shared import hermes_tool

if TYPE_CHECKING:
    import asyncio
    from collections.abc import Callable

_TEXT_DELTA_KIND = "text"
_REASONING_DELTA_KIND = "reasoning"
_HERMES_TOOL_STATUS_ERROR = "error"
_HERMES_TOOL_STATUS_TIMEOUT = "timeout"
_HERMES_TOOL_STATUS_CANCELLED = "cancelled"
_DIRECT_TURN = contextvars.ContextVar[str | None]("apollo_direct_turn", default=None)
_TURN_CALLBACK = "_stream_callback"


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
        detached_fork_origin: Callable[[], str],
        session_env_reader: Callable[[str], str | None] = read_hermes_session_env,
    ) -> None:
        self._detached_fork_origin = detached_fork_origin
        self._session_env_reader = session_env_reader
        self._lock = threading.Lock()
        self._running_agent: Callable[[str], object | None] | None = None
        self._binding: (
            tuple[asyncio.AbstractEventLoop, chat_domain.ChatService] | None
        ) = None

    def bind(
        self,
        loop: asyncio.AbstractEventLoop,
        sink: chat_domain.ChatService,
        *,
        running_agent: Callable[[str], object | None] | None = None,
    ) -> None:
        with self._lock:
            self._binding = (loop, sink)
            self._running_agent = running_agent

    def unbind(self, sink: chat_domain.ChatService) -> None:
        with self._lock:
            if self._binding is not None and self._binding[1] is sink:
                self._binding = None
                self._running_agent = None

    def handle_stream_delta(self, **payload: object) -> None:
        if not _is_apollo_surface(payload.get("surface")):
            return
        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        kind = payload.get("kind")
        is_delivered = turn_id is not None and _DIRECT_TURN.get() == turn_id
        if kind == _TEXT_DELTA_KIND and is_delivered:
            return
        delta = payload.get("delta")
        if not isinstance(delta, str) or not delta:
            return
        conversation_id = self._conversation_id()
        if conversation_id is None:
            return
        if kind == _TEXT_DELTA_KIND:
            self._dispatch(
                lambda sink: sink.on_stream_delta(
                    conversation_id, delta, turn_id=turn_id
                )
            )
        elif kind == _REASONING_DELTA_KIND:
            iteration = _extract_positive_int(payload.get("iteration"))
            self._dispatch(
                lambda sink: sink.on_reasoning_delta(
                    conversation_id, delta, turn_id=turn_id, iteration=iteration
                )
            )

    def handle_stream_end(self, **payload: object) -> None:
        if not _is_apollo_surface(payload.get("surface")):
            return
        conversation_id = self._conversation_id()
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        iteration = _extract_positive_int(payload.get("iteration"))
        finished = payload.get("finished") is True
        error = _extract_non_empty_str(payload.get("error"))

        def end_stream(sink: chat_domain.ChatService) -> None:
            sink.on_stream_end(
                conversation_id,
                finished=finished,
                error=error,
                turn_id=turn_id,
                iteration=iteration,
            )

        self._dispatch(end_stream)

    def handle_api_request_error(
        self, *, error: Mapping[str, str], **payload: object
    ) -> None:
        conversation_id = self._api_conversation_id(payload)
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        api_call_count = _extract_positive_int(payload.get("api_call_count"))
        message = activity.normalize_error_message(error["message"]) or error["type"]
        failure = chat_domain.TurnFailure(
            source=chat_domain.TurnFailureSource.API_REQUEST_ERROR,
            message=message,
            turn_id=turn_id,
            api_call_count=api_call_count,
        )
        self._dispatch(lambda sink: sink.on_api_request_error(conversation_id, failure))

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
                    lambda: sink.on_stream_delta(conversation_id, text, turn_id=turn_id)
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
            if isinstance(row, Mapping) and row.get("role") == "user":
                break
        else:
            return
        content = hermes_persistence.extract_text_content(row.get("content"))
        steer = hermes_persistence.steering_from_content(
            content,
            conversation_id,
            marked=row.get("display_kind") == hermes_persistence.STEER_DISPLAY_KIND,
        )
        client_ids = steer.client_ids if steer else ()
        self._dispatch(
            lambda sink: sink.on_guidance_injected(
                conversation_id, client_ids, turn_id=turn_id
            )
        )

    def handle_post_api_request(self, **payload: object) -> None:
        conversation_id = self._api_conversation_id(payload)
        if conversation_id is None:
            return

        turn_id = _extract_non_empty_str(payload.get("turn_id"))
        api_call_count = _extract_positive_int(payload.get("api_call_count"))
        self._dispatch(
            lambda sink: sink.on_api_request_succeeded(
                conversation_id, turn_id=turn_id, api_call_count=api_call_count
            )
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
        self._dispatch(
            lambda sink: sink.on_interim_message(conversation_id, text, turn_id=turn_id)
        )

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
        self._dispatch(lambda sink: sink.on_tool_start(conversation_id, tool_start))

    def handle_post_tool_call(self, *, duration_ms: int, **payload: object) -> None:
        conversation_id = self._conversation_id()
        if conversation_id is None:
            return
        tool_name = _extract_non_empty_str(payload.get("tool_name"))
        if tool_name is None:
            return

        status = payload.get("status")
        cancelled = status == _HERMES_TOOL_STATUS_CANCELLED
        failed = cancelled or status in (
            _HERMES_TOOL_STATUS_ERROR,
            _HERMES_TOOL_STATUS_TIMEOUT,
        )
        error = (
            chat_domain.STOPPED_STEP_ERROR
            if cancelled
            else _extract_non_empty_str(payload.get("error_message"))
            or _extract_non_empty_str(payload.get("error_type"))
        )
        tool_finish = activity.ToolFinishInput(
            tool_name=tool_name,
            tool_call_id=_extract_non_empty_str(payload.get("tool_call_id")),
            arguments=activity.serialize_tool_payload(payload.get("args")),
            result=activity.serialize_tool_payload(
                _step_result(tool_name, payload.get("result"))
            ),
            duration_ms=None if cancelled else max(0, duration_ms),
            failed=failed,
            error=error if failed else None,
            turn_id=_extract_non_empty_str(payload.get("turn_id")),
            script_tools_finished=_script_tools_finished(
                tool_name, payload.get("result")
            ),
        )
        self._dispatch(lambda sink: sink.on_tool_finish(conversation_id, tool_finish))

    def _dispatch(self, call: Callable[[chat_domain.ChatService], None]) -> None:
        with self._lock:
            binding = self._binding
        if binding is None:
            return

        loop, sink = binding
        try:
            loop.call_soon_threadsafe(call, sink)
        except RuntimeError:
            return

    def _api_conversation_id(self, payload: Mapping[str, object]) -> str | None:
        if not _is_apollo_surface(payload.get("platform")):
            return None
        return self._conversation_id()

    def _conversation_id(self) -> str | None:
        # Hermes runs reviews and side questions on copies of a chat's agent, whose
        # events carry the chat's ID but belong to none of its turns.
        if self._detached_fork_origin():
            return None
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
    if tool_name in android_result.TOOL_NAMES:
        return android_result.for_step(result)
    return result


def _script_tools_finished(tool_name: str, result: object) -> int | None:
    if tool_name != activity.SCRIPT_TOOL_NAME or not isinstance(result, str):
        return None
    try:
        report = json.loads(result)
    except ValueError:
        return None
    if not isinstance(report, Mapping):
        return None
    count = report.get("tool_calls_made")
    return count if isinstance(count, int) else None


def _extract_non_empty_str(raw: object) -> str | None:
    if not isinstance(raw, str):
        return None
    stripped = raw.strip()
    return stripped or None


def _extract_positive_int(raw: object) -> int | None:
    return raw if isinstance(raw, int) and raw > 0 else None
