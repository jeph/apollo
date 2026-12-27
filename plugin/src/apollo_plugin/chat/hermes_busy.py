from __future__ import annotations

import asyncio
import contextvars
import dataclasses
import importlib
import json
import time
import types
from typing import TYPE_CHECKING, Any, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import hermes_persistence
from apollo_plugin.shared import hermes_tool

_HERMES_AGENT_TRACKING_INTERVAL = 0.05
_INTERRUPT_CONTROL = "agent.interrupt_control"

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable, Mapping


class Adapter(Protocol):
    @property
    def gateway_runner(self) -> object: ...


class Source(Protocol):
    platform: Any
    profile: str | None
    chat_id: str
    thread_id: str | None
    user_id: str | None
    message_id: str


class Event(Protocol):
    text: str
    source: Source
    message_id: str | None

    def get_command(self) -> str | None: ...


@dataclasses.dataclass
class _BusyInput:
    event: Event
    refusal: str | None = None


_BUSY_INPUT = contextvars.ContextVar[_BusyInput | None](
    "apollo_busy_input", default=None
)


def is_plain(event: Event) -> bool:
    base = importlib.import_module("gateway.platforms.base")
    base.coerce_plaintext_gateway_command(event)
    return event.get_command() is None


async def dispatch(adapter: object, event: Event, session_key: str) -> None:
    ingress = importlib.import_module("gateway.session_ingress")
    await ingress.dispatch_shared_busy(adapter, event, session_key, durable=True)


async def dispatch_plain(
    adapter: object, event: Event, session_key: str
) -> chat_domain.PendingKind | None:
    busy = _BusyInput(event)
    token = _BUSY_INPUT.set(busy)
    try:
        await dispatch(adapter, event, session_key)
    finally:
        _BUSY_INPUT.reset(token)
    if busy.refusal is not None:
        raise chat_domain.InvalidChatParamsError(busy.refusal)
    if getattr(event, "_gateway_accepted", False):
        return chat_domain.PendingKind.QUEUED
    return None


@dataclasses.dataclass
class BufferedSteer:
    agent: object
    lock: Any
    part: object
    event: Any
    session_key: str
    text: str

    def withdraw(self) -> bool:
        read_parts = hermes_tool.hermes_function(_INTERRUPT_CONTROL, "_steer_parts")
        set_parts = hermes_tool.hermes_function(_INTERRUPT_CONTROL, "_set_steer_parts")
        with self.lock:
            parts: Any = read_parts(self.agent)
            for index, part in enumerate(parts):
                if part is self.part:
                    del parts[index]
                    set_parts(self.agent, parts)
                    return True
        return False

    async def enqueue(self, adapter: Adapter) -> None:
        text = importlib.import_module("gateway.platforms.event").MessageType.TEXT
        follow_up = dataclasses.replace(self.event, message_type=text)
        await enqueue_turn(adapter, follow_up, self.session_key, self.text)


def as_plain_words(event: Event, words: str) -> Event:
    """Return the event as text that never answers an approval or a question."""
    native: Any = event
    return dataclasses.replace(native, text=words, allow_gateway_control=False)


def _runner_method(adapter: Adapter, name: str) -> Callable[..., Any]:
    method: Callable[..., Any] = getattr(adapter.gateway_runner, name)
    return method


async def enqueue_turn(
    adapter: Adapter, event: Event, session_key: str, words: str
) -> None:
    turn = as_plain_words(event, words)
    stop_epoch = _runner_method(adapter, "_route_stop_epoch")(session_key)
    _runner_method(adapter, "_as_fifo_turn")(turn, stop_epoch)
    if await dispatch_plain(adapter, turn, session_key) is None:
        raise chat_domain.GatewayUnavailableError


def uses_steering(adapter: Adapter, event: Event) -> bool:
    mode = _runner_method(adapter, "_effective_busy_input_mode")(event.source)
    return bool(mode == "steer")


def running_agent(adapter: Adapter, session_key: str) -> object | None:
    state = _runner_method(adapter, "_peek_session_state")(session_key)
    return state.turn.agent if state is not None else None


async def has_lost_session(adapter: Adapter, session_key: str) -> bool:
    """Whether the running turn's session has ended, as when Hermes compresses a chat.

    Hermes then drops the turn if a command such as /steer arrives, and answers the
    command unannounced. A queued message lets the turn finish.
    """
    reaped = importlib.import_module("gateway.run_inbound_reaped")
    session_id = await asyncio.to_thread(
        reaped.reaped_session_id, adapter.gateway_runner, session_key
    )
    return session_id is not None


def is_redirecting(adapter: Adapter, session_key: str, event: Event) -> bool:
    """Whether Hermes restarts its running answer with this message added."""
    state = _runner_method(adapter, "_peek_session_state")(session_key)
    if state is None or state.turn.event is None:
        return False
    # The Codex app server adds the message itself, without another API request.
    if getattr(state.turn.agent, "api_mode", None) == "codex_app_server":
        return False
    return bool(state.turn.event.ledger_message_id == event.message_id)


def _awaiting_agent(agent: object | None) -> bool:
    if agent is None:
        return False
    gateway = importlib.import_module("gateway.run")
    return agent is getattr(gateway, "_AGENT_PENDING_SENTINEL", None)


def is_working(adapter: Adapter, session_key: str) -> bool:
    return running_agent(adapter, session_key) is not None


def can_steer(agent: object | None) -> bool:
    return agent is not None and not _awaiting_agent(agent)


def live_steer(
    event: Event, words: str, notes: Iterable[str | None]
) -> tuple[Event, str]:
    lines = "\n".join((hermes_persistence.LIVE_STEER_NOTE, *filter(None, notes), words))
    text = f"{chat_domain.STEER_COMMAND} {lines}"
    native: Any = event
    return dataclasses.replace(native, text=text), text


def agent_for_stream(adapter: Adapter, session_key: str) -> object | None:
    agent = running_agent(adapter, session_key)
    if not _awaiting_agent(agent):
        return agent
    # The synchronous request hook runs on Hermes's turn worker. The gateway
    # loop promotes its pending agent on the next tracking tick.
    deadline = time.monotonic() + 2 * _HERMES_AGENT_TRACKING_INTERVAL
    while time.monotonic() < deadline:
        time.sleep(_HERMES_AGENT_TRACKING_INTERVAL / 5)
        agent = running_agent(adapter, session_key)
        if not _awaiting_agent(agent):
            return agent
    return None


async def agent_for_input(
    adapter: Adapter, session_key: str, event: Event
) -> object | None:
    agent = running_agent(adapter, session_key)
    if agent is None or event.get_command() == "queue":
        return agent
    if _awaiting_agent(agent):
        await asyncio.sleep(_HERMES_AGENT_TRACKING_INTERVAL)
        return running_agent(adapter, session_key)
    return agent


def buffered_steer(
    agent: object, event: Event, session_key: str
) -> BufferedSteer | None:
    lock = getattr(agent, "_pending_steer_lock", None)
    if lock is None:
        return None
    read_parts = hermes_tool.hermes_function(_INTERRUPT_CONTROL, "_steer_parts")
    with lock:
        parts: Any = read_parts(agent)
    for part in reversed(parts):
        if part[0] is not None:
            continue
        steer = hermes_persistence.steering_from_content(
            part[1], event.source.chat_id, marked=False
        )
        if (
            steer
            and steer.client_ids
            and steer.client_ids[0] == event.source.message_id
        ):
            return BufferedSteer(agent, lock, part, event, session_key, steer.text)
    return None


def consume_notice(
    conversation_id: str,
    reply_to: str | None,
    content: str,
    metadata: Mapping[str, object] | None,
) -> bool:
    busy = _BUSY_INPUT.get()
    if busy is None or getattr(busy.event, "_gateway_accepted", False):
        return False
    source = busy.event.source
    if source.chat_id != conversation_id or source.message_id != reply_to:
        return False
    if metadata is not None and metadata.get("notify"):
        busy.refusal = content
    return True


class _Authority(Protocol):
    runner: Any
    persistence: Any
    native_waiters: set[str]
    profile_id: str

    def logical_owner(self, current: str | None) -> str | None: ...

    async def cancel_queued(
        self, actor: object, ref: object, admission_id: str
    ) -> object: ...


def _authority_for_source(runner: object, source: Source) -> _Authority | None:
    authorities = importlib.import_module("gateway.session_authorities")
    identity = importlib.import_module("gateway.session_identity").identity_of(source)
    authority: _Authority | None = (
        authorities.authority_for_home(runner, identity.runtime_home)
        if identity is not None
        else authorities.active_authority(runner)
    )
    return authority


def _session_owner(authority: _Authority, session_key: str) -> str | None:
    current = authority.runner.session_store.peek_session_id(session_key)
    return authority.logical_owner(current)


async def track_paused_messages(
    runner: object, source: Source, session_key: str
) -> None:
    authority = _authority_for_source(runner, source)
    if authority is None:
        return

    def paused_messages() -> list[str]:
        owner = _session_owner(authority, session_key)
        if owner is None:
            return []
        rows = authority.persistence.admissions.list(session_id=owner)
        if not any(row.status == "unknown" for row in rows):
            return []
        return [
            row.admission_id
            for row in rows
            if row.status == "queued"
            and row.principal_id.startswith("messaging:")
            and row.payload.get("native_text_v1", {}).get("route") == session_key
        ]

    # A pause releases the adapter waiters. Hermes must bracket these turns
    # itself when /discard wakes the queue, just as it does for busy follow-ups.
    queued = await asyncio.to_thread(paused_messages)
    if not queued:
        return
    lifecycle = importlib.import_module("gateway.session_producer_lifecycle")
    delivery = types.SimpleNamespace(_producer_delivery=True)
    for admission_id in queued:
        if admission_id in authority.native_waiters:
            continue
        lifecycle.mark_producer_admission(
            authority, delivery, {"admission_id": admission_id, "status": "queued"}
        )


async def cancel_queued(runner: object, source: Source, session_key: str) -> bool:
    authority = _authority_for_source(runner, source)
    if authority is None:
        raise chat_domain.GatewayUnavailableError
    contract = importlib.import_module("gateway.session_contract")
    errors = importlib.import_module("persistence.core.errors")
    principal = "messaging:" + json.dumps(
        [
            source.profile,
            source.platform.value,
            source.chat_id,
            source.thread_id,
            source.user_id,
        ],
        separators=(",", ":"),
    )

    def find_admission() -> object | None:
        session_id = _session_owner(authority, session_key)
        if session_id is None:
            return None
        return authority.persistence.admissions.find(
            principal_id=principal, session_id=session_id, request_id=source.message_id
        )

    try:
        row: Any = await asyncio.to_thread(find_admission)
        if row is None or row.status != "queued":
            return False
        actor = contract.SessionActor(
            principal,
            authority.profile_id,
            frozenset({"session:submit"}),
            plugin_config.PLUGIN_NAME,
        )
        ref = contract.SessionRef(authority.profile_id, row.target_session_id)
        receipt: Any = await authority.cancel_queued(actor, ref, row.admission_id)
    except errors.AuthorityRefusal as exc:
        if exc.reason in {"stale_generation", "unknown_execution", "not_found"}:
            return False
        raise chat_domain.GatewayUnavailableError from exc
    except errors.PersistenceError as exc:
        raise chat_domain.GatewayUnavailableError from exc
    return bool(receipt.status == "terminal" and receipt.outcome == "cancelled")
