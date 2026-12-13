from __future__ import annotations

import asyncio
import contextvars
import dataclasses
import importlib
import json
from typing import TYPE_CHECKING, Any, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import hermes_persistence

_HERMES_AGENT_TRACKING_INTERVAL = 0.05

if TYPE_CHECKING:
    from collections.abc import Mapping


class Source(Protocol):
    platform: Any
    profile: str | None
    chat_id: str
    thread_id: str | None
    user_id: str | None
    message_id: str


class Event(Protocol):
    source: Source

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
        control = importlib.import_module("agent.interrupt_control")
        read_parts = getattr(control, "_steer_parts", None)
        set_parts = getattr(control, "_set_steer_parts", None)
        if not callable(read_parts) or not callable(set_parts):
            return False
        with self.lock:
            parts: Any = read_parts(self.agent)
            for index, part in enumerate(parts):
                if part is self.part:
                    del parts[index]
                    set_parts(self.agent, parts)
                    return True
        return False

    async def enqueue(self, adapter: object) -> None:
        runner = getattr(adapter, "gateway_runner", None)
        as_fifo_turn = getattr(runner, "_as_fifo_turn", None)
        stop_epoch = getattr(runner, "_route_stop_epoch", None)
        if not callable(as_fifo_turn) or not callable(stop_epoch):
            raise chat_domain.GatewayUnavailableError
        follow_up = dataclasses.replace(
            self.event,
            text=self.text,
            message_type=importlib.import_module(
                "gateway.platforms.event"
            ).MessageType.TEXT,
            allow_gateway_control=False,
        )
        as_fifo_turn(follow_up, stop_epoch(self.session_key))
        if await dispatch_plain(adapter, follow_up, self.session_key) is None:
            raise chat_domain.GatewayUnavailableError


def uses_steering(adapter: object, event: Event) -> bool:
    runner = getattr(adapter, "gateway_runner", None)
    mode = getattr(runner, "_effective_busy_input_mode", None)
    if not callable(mode):
        return False
    return bool(mode(event.source) == "steer")


def running_agent(adapter: object, session_key: str) -> object | None:
    runner = getattr(adapter, "gateway_runner", None)
    peek = getattr(runner, "_peek_session_state", None)
    if not callable(peek):
        return None
    state: Any = peek(session_key)
    return state.turn.agent if state is not None else None


async def agent_for_input(
    adapter: object, session_key: str, event: Event
) -> object | None:
    agent = running_agent(adapter, session_key)
    if agent is None or event.get_command() == "queue":
        return agent
    gateway = importlib.import_module("gateway.run")
    if agent is getattr(gateway, "_AGENT_PENDING_SENTINEL", None):
        await asyncio.sleep(_HERMES_AGENT_TRACKING_INTERVAL)
        return running_agent(adapter, session_key)
    return agent


def buffered_steer(
    agent: object, event: Event, session_key: str
) -> BufferedSteer | None:
    lock = getattr(agent, "_pending_steer_lock", None)
    if lock is None:
        return None
    control = importlib.import_module("agent.interrupt_control")
    read_parts = getattr(control, "_steer_parts", None)
    if not callable(read_parts):
        return None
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


async def cancel_queued(runner: object, source: Source, session_key: str) -> bool:
    authorities = importlib.import_module("gateway.session_authorities")
    identity = importlib.import_module("gateway.session_identity").identity_of(source)
    authority = (
        authorities.authority_for_home(runner, identity.runtime_home)
        if identity is not None
        else authorities.active_authority(runner)
    )
    if authority is None or authority.persistence is None:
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
        current = authority.runner.session_store.peek_session_id(session_key)
        session_id = authority.logical_owner(current)
        if not session_id:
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
        receipt = await authority.cancel_queued(actor, ref, row.admission_id)
    except errors.AuthorityRefusal as exc:
        if exc.reason in {"stale_generation", "unknown_execution", "not_found"}:
            return False
        raise chat_domain.GatewayUnavailableError from exc
    except errors.PersistenceError as exc:
        raise chat_domain.GatewayUnavailableError from exc
    return bool(receipt.status == "terminal" and receipt.outcome == "cancelled")
