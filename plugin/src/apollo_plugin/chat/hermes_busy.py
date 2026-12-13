from __future__ import annotations

import asyncio
import contextvars
import dataclasses
import importlib
import json
from typing import TYPE_CHECKING, Any, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain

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
) -> chat_domain.PendingKind:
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
    return chat_domain.PendingKind.STEERING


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
