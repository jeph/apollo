from __future__ import annotations

import asyncio
import collections
import contextlib
import dataclasses
import importlib
import logging
import re
from typing import TYPE_CHECKING, Any, Protocol

from apollo_plugin import config as plugin_config
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import hermes_busy, hermes_media
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.inbox import hermes_adapter as inbox_hermes
from apollo_plugin.live import call_context
from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.prompts import hermes_adapter as prompts_hermes
from apollo_plugin.screen import notes as screen_notes

if TYPE_CHECKING:
    import concurrent.futures
    import pathlib
    from collections.abc import Awaitable, Callable, Mapping, Sequence

    from apollo_plugin.chat import hermes_turn_hooks
    from apollo_plugin.phone import domain as phone_domain
    from apollo_plugin.phone import service as phone_service
    from apollo_plugin.screen import domain as screen_domain
    from apollo_plugin.shared import session_requests

_LOGGER = logging.getLogger(__name__)

APOLLO_MAX_MESSAGE_LENGTH = chat_domain.MAX_MESSAGE_TEXT_BYTES
_INTERNAL_STOP_ANCHOR_PREFIX = "__apollo_stop__"
_INTERNAL_STOP_ANCHOR_HISTORY_SIZE = 64
_FOLLOW_UP_ACK_TIMEOUT_SECONDS = 10
_STOP_TIMEOUT_SECONDS = 10
_START_TIMEOUT_SECONDS = 2
_POLL_SECONDS = 0.02
_APPROVAL_ACTION_TUPLE_LEN = 2
_APPROVAL_ACTION_WITH_STYLE_LEN = 3


class GatewaySessionController(Protocol):
    async def connect(self, relay_url_override: str | None = None) -> bool: ...

    async def disconnect(self) -> None: ...


class _AdapterHost(Protocol):
    gateway_runner: object

    def is_ready_for_dispatch(self) -> bool: ...

    def has_active_session(self, event: object) -> bool: ...

    def session_key_for_source(self, source: object) -> str: ...

    def build_inbound_source(
        self,
        conversation_id: str,
        client_message_id: str,
        sender: chat_domain.AuthenticatedSender,
    ) -> hermes_busy.Source: ...

    def handle_message(self, event: object) -> Awaitable[object]: ...


@dataclasses.dataclass(frozen=True)
class _ClarifyHookCall:
    chat_id: str
    question: str
    choices: Sequence[object] | None
    clarify_id: str
    session_key: str
    metadata: Mapping[str, object] | None = None


@dataclasses.dataclass(frozen=True)
class _ModelPickerHookCall:
    chat_id: str
    providers: Sequence[object]
    current_model: str
    current_provider: str
    session_key: str
    on_model_selected: Callable[[str, str, str], Awaitable[str | None]]
    metadata: Mapping[str, object] | None = None


@dataclasses.dataclass(frozen=True)
class _ChoicePickerHookCall:
    chat_id: str
    title: str
    choices: Sequence[object]
    session_key: str
    on_choice_selected: Callable[[str, str], Awaitable[str | None]]
    metadata: Mapping[str, object] | None = None


@dataclasses.dataclass(frozen=True)
class _SlashConfirmHookCall:
    chat_id: str
    title: str
    message: str
    session_key: str
    confirm_id: str
    metadata: Mapping[str, object] | None = None


@dataclasses.dataclass(frozen=True)
class PlatformAdapterRuntime:
    session: GatewaySessionController
    chat_service: chat_domain.ChatService
    stop_anchor_id_factory: Callable[[], str]
    turn_hook_bridge: hermes_turn_hooks.HermesTurnHookBridge
    private_dir: pathlib.Path | None = None
    inbox: inbox_domain.InboxService | None = None
    prompt_service: prompts_domain.PromptService | None = None
    prompt_bridge: prompts_hermes.HermesPromptBridge | None = None
    on_connected: Callable[[asyncio.AbstractEventLoop], None] | None = None
    on_disconnected: Callable[[], None] | None = None
    close_resources: Callable[[], None] | None = None
    suggest_emoji: Callable[[str, str], None] | None = None
    screens: screen_domain.ScreenService | None = None
    phone: phone_service.PhoneControlService | None = None


@dataclasses.dataclass(frozen=True)
class HermesPlatformSymbols:
    base_adapter_cls: Any
    send_result_cls: Callable[..., object]
    platform_factory: Callable[[str], object]
    message_event_cls: Callable[..., object]
    text_message_type: object
    command_message_type: object
    translate: Callable[[str], str]


class LateBoundTurnDispatcher:
    def __init__(self) -> None:
        self._target: chat_domain.ChatTurnDispatcher | None = None

    def bind(self, target: chat_domain.ChatTurnDispatcher) -> None:
        self._target = target

    def running_agent(self, session_key: str) -> object | None:
        return hermes_busy.agent_for_stream(self._target, session_key)

    async def dispatch_message(
        self,
        message: chat_domain.InboundChatMessage,
    ) -> chat_domain.PendingKind | None:
        if self._target is None:
            raise chat_domain.GatewayUnavailableError
        return await self._target.dispatch_message(message)

    async def cancel_queued(
        self,
        conversation_id: str,
        client_message_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        if self._target is None:
            raise chat_domain.GatewayUnavailableError
        return await self._target.cancel_queued(
            conversation_id, client_message_id, sender=sender
        )

    async def stop_conversation(
        self,
        conversation_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        if self._target is None:
            raise chat_domain.GatewayUnavailableError
        return await self._target.stop_conversation(conversation_id, sender=sender)

    def remove_session_routes(self, session_ids: Sequence[str]) -> None:
        if self._target is None:
            return
        cleaner = getattr(self._target, "remove_session_routes", None)
        if callable(cleaner):
            cleaner(session_ids)


def extract_relay_url_override(platform_config: object) -> str | None:
    extra = getattr(platform_config, "extra", None)
    if not isinstance(extra, dict):
        return None
    candidate = extra.get("relay_url")
    return candidate if isinstance(candidate, str) else None


def map_processing_outcome(outcome: object) -> chat_domain.TurnStatus:
    raw_value = getattr(outcome, "value", outcome)
    if raw_value == "success":
        return chat_domain.TurnStatus.FINISHED
    if raw_value == "cancelled":
        return chat_domain.TurnStatus.STOPPED
    return chat_domain.TurnStatus.FAILED


def _load_hermes_symbols(
    symbols: HermesPlatformSymbols | None,
) -> HermesPlatformSymbols:
    if symbols is not None:
        return symbols
    base_mod: Any = importlib.import_module("gateway.platforms.base")
    config_mod: Any = importlib.import_module("gateway.config")
    event_mod: Any = importlib.import_module("gateway.platforms.event")
    return HermesPlatformSymbols(
        base_adapter_cls=base_mod.BasePlatformAdapter,
        send_result_cls=base_mod.SendResult,
        platform_factory=config_mod.Platform,
        message_event_cls=event_mod.MessageEvent,
        text_message_type=event_mod.MessageType.TEXT,
        command_message_type=event_mod.MessageType.COMMAND,
        translate=importlib.import_module("agent.i18n").t,
    )


@dataclasses.dataclass
class _ProcessingTurn:
    client_id: str | None
    steers: list[hermes_busy.BufferedSteer] = dataclasses.field(default_factory=list)
    stopped: bool = False


@dataclasses.dataclass
class _FollowUp:
    event: hermes_busy.Event
    ack: asyncio.Future[str | None]


class _ApolloAdapterCore:
    def __init__(
        self,
        *,
        runtime: PlatformAdapterRuntime,
        symbols: HermesPlatformSymbols,
        relay_url_override: str | None,
    ) -> None:
        self._runtime = runtime
        self._symbols = symbols
        self._relay_url_override = relay_url_override
        self._internal_stop_anchors: collections.deque[str] = collections.deque(
            maxlen=_INTERNAL_STOP_ANCHOR_HISTORY_SIZE,
        )
        self._running_stops: dict[str, asyncio.Event] = {}
        self._background_tasks: set[asyncio.Task[object]] = set()
        self._media_cleanup: dict[str, contextlib.ExitStack] = {}
        self._follow_ups: dict[tuple[str, str], _FollowUp] = {}
        self._processing: dict[str, _ProcessingTurn] = {}
        self._screen_offers = screen_notes.ScreenOffers()
        self._call_notes = call_context.CallNotes()
        self._loop: asyncio.AbstractEventLoop | None = None

    @property
    def turn_hook_bridge(self) -> hermes_turn_hooks.HermesTurnHookBridge:
        return self._runtime.turn_hook_bridge

    async def connect(self) -> bool:
        connected = await self._runtime.session.connect(self._relay_url_override)
        if not connected:
            return False
        self._loop = asyncio.get_running_loop()
        if self._runtime.on_connected is not None:
            self._runtime.on_connected(self._loop)
        return True

    def look_at_screen(
        self, conversation_id: str, *, picture: bool
    ) -> concurrent.futures.Future[screen_domain.Look] | None:
        if self._loop is None or self._runtime.screens is None:
            return None
        return asyncio.run_coroutine_threadsafe(
            self._runtime.screens.look(conversation_id, picture=picture), self._loop
        )

    def control_phone(
        self,
        conversation_id: str,
        action: phone_domain.Action,
        permit: session_requests.SendPermit,
    ) -> concurrent.futures.Future[phone_domain.Report] | None:
        if self._loop is None or self._runtime.phone is None:
            return None
        return asyncio.run_coroutine_threadsafe(
            self._runtime.phone.act(conversation_id, action, permit), self._loop
        )

    def screen_access(self, client_message_id: str) -> screen_notes.Access | None:
        return self._screen_offers.screen_access(client_message_id)

    def call_note(self, client_message_id: str) -> str | None:
        return self._call_notes.call_note(client_message_id)

    async def disconnect(self) -> None:
        self._loop = None
        try:
            await self._runtime.session.disconnect()
        finally:
            self._cancel_background_tasks()
            for cleanup in self._media_cleanup.values():
                cleanup.close()
            self._media_cleanup.clear()
            self._processing.clear()
            if self._runtime.on_disconnected is not None:
                self._runtime.on_disconnected()
            if self._runtime.prompt_service is not None:
                self._runtime.prompt_service.close()
            self._runtime.chat_service.close()
            if self._runtime.close_resources is not None:
                self._runtime.close_resources()

    async def dispatch_message(
        self,
        host: _AdapterHost,
        message: chat_domain.InboundChatMessage,
    ) -> chat_domain.PendingKind | None:
        if not host.is_ready_for_dispatch():
            raise chat_domain.GatewayUnavailableError

        self._screen_offers.remember(
            message.client_message_id,
            screen_notes.offered(
                can_show_screen=message.can_show_screen,
                can_control_phone=message.can_control_phone,
            ),
        )
        if message.call_context:
            self._call_notes.remember(message.client_message_id, message.call_context)
        source = host.build_inbound_source(
            message.conversation_id, message.client_message_id, message.sender
        )
        with contextlib.ExitStack() as cleanup:
            media = await hermes_media.inbound(
                message.attachments, message.text, cleanup
            )
            if not media:
                media["message_type"] = (
                    self._symbols.command_message_type
                    if message.text.lstrip().startswith("/")
                    else self._symbols.text_message_type
                )
            event: Any = self._symbols.message_event_cls(
                text=message.text,
                user_id=message.sender.device_id,
                user_name=message.sender.device_name,
                source=source,
                message_id=message.client_message_id,
                reply_to_message_id=str(message.reply_to.card_id)
                if message.reply_to
                else None,
                reply_to_text=(message.reply_to.raw_content or message.reply_to.content)
                if message.reply_to
                else None,
                **media,
            )
            pending = await self._deliver(host, event, message)
            if message.attachments and pending is not chat_domain.PendingKind.STEERING:
                self._media_cleanup[message.client_message_id] = cleanup.pop_all()
            return pending

    async def _deliver(
        self,
        host: _AdapterHost,
        event: hermes_busy.Event,
        message: chat_domain.InboundChatMessage,
    ) -> chat_domain.PendingKind | None:
        if message.from_live:
            await self._wait_for_earlier_input(host, event, message.conversation_id)
        guarded = host.has_active_session(event)
        busy = guarded or self._runtime.chat_service.has_active_turn(
            message.conversation_id
        )
        if message.from_live:
            busy = busy or hermes_busy.is_working(
                host, host.session_key_for_source(event.source)
            )
        if busy and (message.follow_up_text is not None or hermes_busy.is_plain(event)):
            deliver = self._deliver_live if message.from_live else self._deliver_busy
            return await deliver(host, event, message, guarded=guarded)
        if message.from_live:
            # Another turn can start before Hermes looks at this one.
            event = hermes_busy.as_plain_words(event, message.text)
        if event.get_command() == "discard":
            await hermes_busy.track_paused_messages(
                host.gateway_runner,
                event.source,
                host.session_key_for_source(event.source),
            )
        await host.handle_message(event)
        if message.attachments and getattr(event, "_gateway_accepted", True) is False:
            raise chat_domain.GatewayUnavailableError
        return None

    async def _wait_for_earlier_input(
        self, host: _AdapterHost, event: hermes_busy.Event, conversation_id: str
    ) -> None:
        chat = self._runtime.chat_service
        key = host.session_key_for_source(event.source)
        if not await _wait_until(
            lambda: not chat.is_stopping(conversation_id), _STOP_TIMEOUT_SECONDS
        ):
            raise chat_domain.GatewayUnavailableError
        await _wait_until(
            lambda: (
                hermes_busy.is_working(host, key)
                or not (
                    host.has_active_session(event)
                    or chat.has_active_turn(conversation_id)
                )
            ),
            _START_TIMEOUT_SECONDS,
        )

    async def _deliver_live(
        self,
        host: _AdapterHost,
        event: hermes_busy.Event,
        message: chat_domain.InboundChatMessage,
        *,
        guarded: bool,
    ) -> chat_domain.PendingKind | None:
        key = host.session_key_for_source(event.source)
        chat = self._runtime.chat_service
        words = message.follow_up_text or message.text
        if (
            message.attachments
            or chat.has_queued_messages(message.conversation_id)
            or not chat.has_active_turn(message.conversation_id)
            or not hermes_busy.can_steer(
                await hermes_busy.agent_for_input(host, key, event)
            )
        ):
            await hermes_busy.enqueue_turn(host, event, key, words)
            return (
                chat_domain.PendingKind.QUEUED
                if message.attachments
                else chat_domain.PendingKind.DEFERRED_STEER
            )
        turn = self._processing.get(message.conversation_id)
        access_note = (
            self._screen_offers.join_turn(turn.client_id, message.client_message_id)
            if turn is not None and turn.client_id is not None
            else None
        )
        call_note = self._call_notes.call_note(message.client_message_id)
        steer, text = hermes_busy.live_steer(event, words, (access_note, call_note))
        return await self._deliver_busy(
            host, steer, dataclasses.replace(message, text=text), guarded=guarded
        )

    async def _deliver_busy(
        self,
        host: _AdapterHost,
        event: hermes_busy.Event,
        message: chat_domain.InboundChatMessage,
        *,
        guarded: bool,
    ) -> chat_domain.PendingKind | None:
        key = host.session_key_for_source(event.source)
        turn = self._processing.get(message.conversation_id)
        agent = await hermes_busy.agent_for_input(host, key, event)
        is_follow_up = message.follow_up_text is not None
        if is_follow_up:
            result = await self._deliver_command(host, event, message, guarded=guarded)
        else:
            result = await hermes_busy.dispatch_plain(host, event, key)
        if result is chat_domain.PendingKind.QUEUED:
            if (
                not is_follow_up
                and not message.attachments
                and hermes_busy.uses_steering(host, event)
            ):
                return chat_domain.PendingKind.DEFERRED_STEER
            return result
        steer = hermes_busy.buffered_steer(agent, event, key)
        if steer is None:
            latest = hermes_busy.running_agent(host, key)
            if latest is not agent:
                steer = hermes_busy.buffered_steer(latest, event, key)
        if steer is None:
            return result
        current = self._processing.get(message.conversation_id)
        if current is not None and (turn is None or current is turn):
            current.steers.append(steer)
            return chat_domain.PendingKind.STEERING
        if steer.withdraw() and not (turn and turn.stopped):
            await steer.enqueue(host)
            return chat_domain.PendingKind.DEFERRED_STEER
        return None

    async def _deliver_command(
        self,
        host: _AdapterHost,
        event: hermes_busy.Event,
        message: chat_domain.InboundChatMessage,
        *,
        guarded: bool,
    ) -> chat_domain.PendingKind | None:
        key = (message.conversation_id, message.client_message_id)
        ack = asyncio.Future[str | None]()
        self._follow_ups[key] = _FollowUp(event, ack)
        try:
            if guarded:
                await host.handle_message(event)
            else:
                await hermes_busy.dispatch(
                    host, event, host.session_key_for_source(event.source)
                )
            if getattr(event, "_gateway_accepted", False):
                return None
            async with asyncio.timeout(_FOLLOW_UP_ACK_TIMEOUT_SECONDS):
                reply = await ack
            return self._command_kind(reply) if reply is not None else None
        except TimeoutError as exc:
            raise chat_domain.GatewayUnavailableError from exc
        finally:
            self._follow_ups.pop(key, None)

    def _resolve_follow_up(
        self, conversation_id: str, client_id: str | None, reply: str | None
    ) -> bool:
        if client_id is None:
            return False
        follow_up = self._follow_ups.get((conversation_id, client_id))
        if follow_up is None or follow_up.ack.done():
            return False
        if reply is not None and getattr(follow_up.event, "_gateway_accepted", False):
            return False
        follow_up.ack.set_result(reply)
        return True

    def _command_kind(self, reply: str) -> chat_domain.PendingKind:
        translate = self._symbols.translate
        if reply.startswith(translate("gateway.queue.queued")):
            return chat_domain.PendingKind.QUEUED
        if reply in {
            translate("gateway.steer.queued_starting"),
            translate("gateway.steer.queued_no_agent"),
        }:
            return chat_domain.PendingKind.DEFERRED_STEER
        parts = re.split(r"\{(?:target|preview)\}", translate("gateway.steer.queued"))
        pattern = ".*".join(map(re.escape, parts))
        if re.fullmatch(pattern, reply, re.DOTALL):
            return chat_domain.PendingKind.STEERING
        raise chat_domain.InvalidChatParamsError(reply)

    async def cancel_queued(
        self,
        host: _AdapterHost,
        conversation_id: str,
        client_message_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        if not host.is_ready_for_dispatch():
            raise chat_domain.GatewayUnavailableError
        source = host.build_inbound_source(conversation_id, client_message_id, sender)
        cancelled = await hermes_busy.cancel_queued(
            host.gateway_runner, source, host.session_key_for_source(source)
        )
        if cancelled:
            self._release_media(client_message_id)
        return cancelled

    def _release_media(self, client_message_id: str) -> None:
        cleanup = self._media_cleanup.pop(client_message_id, None)
        if cleanup is not None:
            cleanup.close()

    async def stop_conversation(
        self,
        host: _AdapterHost,
        conversation_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        if not host.is_ready_for_dispatch():
            raise chat_domain.GatewayUnavailableError

        if not self._runtime.chat_service.has_active_turn(conversation_id):
            probe = self._build_stop_event(host, conversation_id, sender, anchor="")
            if not host.has_active_session(probe) and not hermes_busy.is_working(
                host, host.session_key_for_source(probe.source)
            ):
                return False

        anchor = (
            f"{_INTERNAL_STOP_ANCHOR_PREFIX}{self._runtime.stop_anchor_id_factory()}"
        )
        event = self._build_stop_event(host, conversation_id, sender, anchor=anchor)
        self._internal_stop_anchors.append(anchor)
        handled = self._running_stops[anchor] = asyncio.Event()
        try:
            await host.handle_message(event)
            if getattr(event, "_gateway_accepted", False):
                with contextlib.suppress(TimeoutError):
                    async with asyncio.timeout(_STOP_TIMEOUT_SECONDS):
                        await handled.wait()
        finally:
            del self._running_stops[anchor]
        return True

    def _build_stop_event(
        self,
        host: _AdapterHost,
        conversation_id: str,
        sender: chat_domain.AuthenticatedSender,
        *,
        anchor: str,
    ) -> hermes_busy.Event:
        source = host.build_inbound_source(conversation_id, anchor, sender)
        event: Any = self._symbols.message_event_cls(
            text="/stop",
            message_type=self._symbols.command_message_type,
            user_id=sender.device_id,
            user_name=sender.device_name,
            source=source,
            message_id=anchor,
        )
        return event

    def _is_internal_stop_anchor(self, message_id: str | None) -> bool:
        return message_id is not None and message_id in self._internal_stop_anchors

    async def on_processing_start(self, event: object) -> None:
        client_message_id = _extract_client_message_id(event)
        if self._is_internal_stop_anchor(client_message_id):
            return
        conversation_id = _extract_conversation_id(event)
        if conversation_id is None:
            return
        self._resolve_follow_up(conversation_id, client_message_id, None)
        self._processing[conversation_id] = _ProcessingTurn(client_message_id)
        if self._runtime.prompt_service is not None:
            await self._runtime.prompt_service.on_conversation_turn_started(
                conversation_id,
            )
        await self._runtime.chat_service.on_turn_started(
            conversation_id,
            client_message_id=client_message_id,
        )

    async def send(
        self,
        chat_id: str,
        content: str,
        *,
        reply_to: str | None = None,
        metadata: Mapping[str, object] | None = None,
        is_status: bool = False,
    ) -> object:
        if chat_id == inbox_domain.INBOX_CHAT_ID:
            return self._deliver_inbox(content, metadata)
        if self._is_internal_stop_anchor(reply_to):
            return self._symbols.send_result_cls(
                success=True,
                message_id=f"stop-ack-{reply_to}",
            )
        conversation_id = _resolve_send_conversation_id(chat_id, metadata)
        if conversation_id is None:
            return self._symbols.send_result_cls(
                success=False,
                error="missing Apollo conversation_id",
            )
        if hermes_busy.consume_notice(
            conversation_id, reply_to, content, metadata
        ) or self._resolve_follow_up(conversation_id, reply_to, content):
            return self._symbols.send_result_cls(
                success=True, message_id=f"follow-up-{reply_to}"
            )
        text = hermes_media.without_media_directives(content)
        chat = self._runtime.chat_service
        if is_status:
            message_id = await chat.on_status(conversation_id, text)
        else:
            message_id = await chat.on_assistant_reply(
                conversation_id,
                text,
                reply_to_client_message_id=reply_to,
                is_interim=metadata is not None and bool(metadata.get("_interim_send")),
            )
        return self._symbols.send_result_cls(
            success=True,
            message_id=message_id,
        )

    async def send_media(
        self,
        chat_id: str,
        path: str,
        caption: str | None,
        name: str | None = None,
        *,
        inline_image: bool = False,
    ) -> object:
        if not self._runtime.private_dir or chat_id == inbox_domain.INBOX_CHAT_ID:
            return self._symbols.send_result_cls(
                success=False, error="Media requires an Apollo conversation"
            )
        try:
            upload = await hermes_media.outbound(path, name, self._runtime.private_dir)
            if inline_image:
                upload = dataclasses.replace(upload, inline_image=True)
            message_id = await self._runtime.chat_service.on_assistant_attachment(
                chat_id, upload, caption=caption or ""
            )
        except (OSError, ValueError, chat_domain.ChatError) as exc:
            _LOGGER.warning(
                "Apollo attachment delivery failed (%s)", type(exc).__name__
            )
            return self._symbols.send_result_cls(
                success=False, error="Could not deliver Apollo attachment"
            )
        return self._symbols.send_result_cls(success=True, message_id=message_id)

    def _deliver_inbox(
        self, content: str, metadata: Mapping[str, object] | None
    ) -> object:
        inbox = self._runtime.inbox
        if inbox is None or not content.strip():
            return self._symbols.send_result_cls(
                success=False, error="Inbox delivery unavailable or empty"
            )
        body = inbox_hermes.unwrap_cron_response(content, metadata)
        card = inbox.deliver(
            title=inbox_hermes.cron_title(metadata),
            content=body,
            raw_content=content if body != content else None,
        )
        return self._symbols.send_result_cls(success=True, message_id=str(card.card_id))

    def _prompt_target(
        self, chat_id: str, metadata: Mapping[str, object] | None
    ) -> (
        tuple[str, prompts_domain.PromptService, prompts_hermes.HermesPromptBridge]
        | str
    ):
        conversation_id = _resolve_send_conversation_id(chat_id, metadata)
        if conversation_id is None:
            return "missing Apollo conversation_id"
        service = self._runtime.prompt_service
        bridge = self._runtime.prompt_bridge
        if service is None or bridge is None:
            return "Apollo prompt service unavailable"
        return conversation_id, service, bridge

    async def send_clarify(self, call: _ClarifyHookCall) -> object:
        target = self._prompt_target(call.chat_id, call.metadata)
        if isinstance(target, str):
            return self._symbols.send_result_cls(success=False, error=target)
        conversation_id, prompt_service, prompt_bridge = target
        flattened_choices = prompts_hermes.flatten_clarify_choices(call.choices)
        prompt = await prompt_service.open_question(
            prompts_domain.OpenQuestionInput(
                clarify_id=call.clarify_id,
                conversation_id=conversation_id,
                session_key=call.session_key,
                raw_question=call.question,
                raw_choices=flattened_choices or None,
                multi_select=prompt_bridge.is_clarify_multi_select(call.clarify_id),
                extra_skip_hints=prompt_bridge.clarify_skip_hints(),
            ),
        )
        return self._symbols.send_result_cls(
            success=True,
            message_id=prompt.prompt_id,
        )

    async def retire_clarify_card(self, clarify_id: str, notice: str) -> None:
        prompt_service = self._runtime.prompt_service
        prompt_bridge = self._runtime.prompt_bridge
        if prompt_service is None or prompt_bridge is None:
            return
        conversation_id = prompt_service.find_conversation_for_hermes_prompt(
            kind=prompts_domain.PromptKind.QUESTION,
            hermes_id=clarify_id,
        )
        if conversation_id is None:
            return
        stop_requested = self._runtime.chat_service.is_stop_requested(conversation_id)
        reason = prompt_bridge.classify_clarify_retire_notice(
            notice,
            stop_requested=stop_requested,
        )
        await prompt_service.close_prompt_by_hermes_id(
            kind=prompts_domain.PromptKind.QUESTION,
            hermes_id=clarify_id,
            reason=reason,
        )

    async def send_exec_approval_prompt(self, prompt: object) -> object:
        chat_id = str(getattr(prompt, "chat_id", "") or "")
        raw_metadata = getattr(prompt, "metadata", None)
        metadata = raw_metadata if isinstance(raw_metadata, dict) else None
        target = self._prompt_target(chat_id, metadata)
        if isinstance(target, str):
            return self._symbols.send_result_cls(success=False, error=target)
        conversation_id, prompt_service, prompt_bridge = target
        session_key = str(getattr(prompt, "session_key", "") or "")
        command = str(getattr(prompt, "command", "") or "")
        raw_description = getattr(prompt, "description", None)
        raw_reason = raw_description if isinstance(raw_description, str) else None
        smart_denied = bool(getattr(prompt, "smart_denied", False))
        raw_request_id = getattr(prompt, "request_id", None)
        request_id = (
            raw_request_id.strip()
            if isinstance(raw_request_id, str) and raw_request_id.strip()
            else None
        )
        raw_actions = _extract_raw_approval_actions(getattr(prompt, "actions", ()))
        active = await prompt_service.open_approval(
            prompts_domain.OpenApprovalInput(
                conversation_id=conversation_id,
                session_key=session_key,
                command=command,
                raw_actions=raw_actions,
                request_id=request_id,
                raw_reason=raw_reason,
                smart_denied=smart_denied,
                timeout_seconds=prompt_bridge.approval_timeout_seconds(),
                generic_reasons=prompt_bridge.generic_approval_reasons(),
            ),
        )
        if request_id is not None and session_key:
            self._attach_approval_settle_observer(
                prompt_service=prompt_service,
                prompt_bridge=prompt_bridge,
                session_key=session_key,
                request_id=request_id,
            )
        return self._symbols.send_result_cls(
            success=True,
            message_id=active.prompt_id,
        )

    def _attach_approval_settle_observer(
        self,
        *,
        prompt_service: prompts_domain.PromptService,
        prompt_bridge: prompts_hermes.HermesPromptBridge,
        session_key: str,
        request_id: str,
    ) -> None:
        loop = asyncio.get_running_loop()

        def _on_settle(raw_reason: str) -> None:
            close_reason = prompts_hermes.map_approval_settle_reason(raw_reason)
            try:
                loop.call_soon_threadsafe(
                    self._schedule_background_prompt_close,
                    prompt_service,
                    prompts_domain.PromptKind.APPROVAL,
                    request_id,
                    close_reason,
                )
            except RuntimeError:
                return

        observed = prompt_bridge.observe_approval_settle(
            session_key,
            request_id,
            _on_settle,
        )
        if not observed:
            self._schedule_background_prompt_close(
                prompt_service,
                prompts_domain.PromptKind.APPROVAL,
                request_id,
                prompts_domain.PromptCloseReason.CANCELLED,
            )

    def _schedule_background_prompt_close(
        self,
        prompt_service: prompts_domain.PromptService,
        kind: prompts_domain.PromptKind,
        hermes_id: str,
        reason: prompts_domain.PromptCloseReason,
    ) -> None:
        task: asyncio.Task[object] = asyncio.create_task(
            prompt_service.close_prompt_by_hermes_id(
                kind=kind,
                hermes_id=hermes_id,
                reason=reason,
            ),
        )
        self._background_tasks.add(task)
        task.add_done_callback(self._on_background_task_done)

    def _on_background_task_done(self, task: asyncio.Task[object]) -> None:
        self._background_tasks.discard(task)
        if task.cancelled():
            return
        exc = task.exception()
        if exc is not None:
            _LOGGER.warning("background prompt close task failed: %s", exc)

    def _cancel_background_tasks(self) -> None:
        for task in list(self._background_tasks):
            if not task.done():
                task.cancel()
        self._background_tasks.clear()

    async def send_model_picker(self, call: _ModelPickerHookCall) -> object:
        target = self._prompt_target(call.chat_id, call.metadata)
        if isinstance(target, str):
            return self._symbols.send_result_cls(success=False, error=target)
        conversation_id, prompt_service, prompt_bridge = target
        raw_providers = _extract_raw_model_picker_providers(
            call.providers,
            prompt_bridge=prompt_bridge,
        )
        if not raw_providers:
            return self._symbols.send_result_cls(
                success=False,
                error="model picker has no providers",
            )
        try:
            active = await prompt_service.open_model_picker(
                prompts_domain.OpenModelPickerInput(
                    conversation_id=conversation_id,
                    session_key=call.session_key,
                    chat_id=call.chat_id,
                    raw_providers=raw_providers,
                    on_model_selected=call.on_model_selected,
                    current_model=call.current_model,
                    current_provider=call.current_provider,
                    current_provider_name=prompt_bridge.provider_display_name(
                        call.current_provider,
                    ),
                    warning_confirm_label=prompt_bridge.model_warning_confirm_label(),
                    cancel_label=prompt_bridge.cancel_label(),
                ),
            )
        except prompts_domain.PromptError as exc:
            return self._symbols.send_result_cls(
                success=False,
                error=exc.details,
            )
        return self._symbols.send_result_cls(
            success=True,
            message_id=active.prompt_id,
        )

    async def send_choice_picker(self, call: _ChoicePickerHookCall) -> object:
        target = self._prompt_target(call.chat_id, call.metadata)
        if isinstance(target, str):
            return self._symbols.send_result_cls(success=False, error=target)
        conversation_id, prompt_service, prompt_bridge = target
        raw_choices = _extract_raw_choice_picker_options(call.choices)
        if not raw_choices:
            return self._symbols.send_result_cls(
                success=False,
                error="choice picker has no options",
            )
        try:
            active = await prompt_service.open_choice_picker(
                prompts_domain.OpenChoicePickerInput(
                    conversation_id=conversation_id,
                    session_key=call.session_key,
                    chat_id=call.chat_id,
                    raw_title=call.title,
                    raw_choices=raw_choices,
                    on_choice_selected=call.on_choice_selected,
                    is_offer=prompt_bridge.is_usage_limit_offer_title(call.title),
                ),
            )
        except prompts_domain.PromptError as exc:
            return self._symbols.send_result_cls(
                success=False,
                error=exc.details,
            )
        return self._symbols.send_result_cls(
            success=True,
            message_id=active.prompt_id,
        )

    async def send_slash_confirm(self, call: _SlashConfirmHookCall) -> object:
        target = self._prompt_target(call.chat_id, call.metadata)
        if isinstance(target, str):
            return self._symbols.send_result_cls(success=False, error=target)
        conversation_id, prompt_service, prompt_bridge = target
        approve_once_label, always_approve_label, cancel_label = (
            prompt_bridge.slash_confirm_action_labels()
        )
        try:
            active = await prompt_service.open_slash_confirm(
                prompts_domain.OpenSlashConfirmInput(
                    conversation_id=conversation_id,
                    session_key=call.session_key,
                    confirm_id=call.confirm_id,
                    title=call.title,
                    raw_message=call.message,
                    approve_once_label=approve_once_label,
                    always_approve_label=always_approve_label,
                    cancel_label=cancel_label,
                    timeout_seconds=prompt_bridge.slash_confirm_timeout_seconds(),
                ),
            )
        except prompts_domain.PromptError as exc:
            return self._symbols.send_result_cls(
                success=False,
                error=exc.details,
            )
        return self._symbols.send_result_cls(
            success=True,
            message_id=active.prompt_id,
        )

    async def on_processing_complete(
        self,
        host: _AdapterHost,
        event: object,
        outcome: object,
    ) -> None:
        client_message_id = _extract_client_message_id(event)
        if client_message_id is not None and self._is_internal_stop_anchor(
            client_message_id
        ):
            handled = self._running_stops.get(client_message_id)
            if handled is not None:
                handled.set()
            return
        conversation_id = _extract_conversation_id(event)
        if conversation_id is None:
            return
        if client_message_id is not None:
            self._release_media(client_message_id)
        status = map_processing_outcome(outcome)
        turn = self._processing.get(conversation_id)
        if turn is not None and turn.client_id == client_message_id:
            del self._processing[conversation_id]
            turn.stopped = (
                status is chat_domain.TurnStatus.STOPPED
                or self._runtime.chat_service.is_stop_requested(conversation_id)
            )
            await self._recover_steers(host, turn)
        await self._runtime.chat_service.on_turn_completed(
            conversation_id,
            status,
            client_message_id=client_message_id,
        )
        suggest = self._runtime.suggest_emoji
        text = getattr(event, "text", None)
        if (
            suggest
            and status is chat_domain.TurnStatus.FINISHED
            and isinstance(text, str)
        ):
            suggest(conversation_id, text)
        if (
            self._runtime.prompt_service is not None
            and not self._runtime.chat_service.has_active_turn(conversation_id)
        ):
            await self._runtime.prompt_service.on_conversation_turn_completed(
                conversation_id,
            )

    async def _recover_steers(self, host: _AdapterHost, turn: _ProcessingTurn) -> None:
        for steer in turn.steers:
            if not steer.withdraw() or turn.stopped:
                continue
            try:
                await steer.enqueue(host)
            except Exception:
                _LOGGER.exception("Hermes could not queue a late steering message")
                continue
            source = steer.event.source
            self._runtime.chat_service.on_guidance_queued(
                source.chat_id, source.message_id
            )


class _ApolloAdapterMixin:
    MAX_MESSAGE_LENGTH = APOLLO_MAX_MESSAGE_LENGTH
    _EA_CMD_BUDGET = APOLLO_MAX_MESSAGE_LENGTH
    reports_partial_delivery = False
    _apollo_core: _ApolloAdapterCore
    _running: bool
    _message_handler: object | None
    _source_session_key: Callable[[object], str]

    @property
    def authorization_is_upstream(self) -> bool:
        return True

    @property
    def turn_hook_bridge(self) -> hermes_turn_hooks.HermesTurnHookBridge:
        return self._apollo_core.turn_hook_bridge

    def look_at_screen(
        self, conversation_id: str, *, picture: bool
    ) -> concurrent.futures.Future[screen_domain.Look] | None:
        return self._apollo_core.look_at_screen(conversation_id, picture=picture)

    def control_phone(
        self,
        conversation_id: str,
        action: phone_domain.Action,
        permit: session_requests.SendPermit,
    ) -> concurrent.futures.Future[phone_domain.Report] | None:
        return self._apollo_core.control_phone(conversation_id, action, permit)

    def screen_access(self, client_message_id: str) -> screen_notes.Access | None:
        return self._apollo_core.screen_access(client_message_id)

    def call_note(self, client_message_id: str) -> str | None:
        return self._apollo_core.call_note(client_message_id)

    def is_ready_for_dispatch(self) -> bool:
        return bool(self._running and self._message_handler is not None)

    def has_active_session(self, event: object) -> bool:
        active_sessions = getattr(self, "_active_sessions", None)
        session_key_fn = getattr(self, "_event_session_key", None)
        if not isinstance(active_sessions, dict) or not callable(session_key_fn):
            return False
        session_key = session_key_fn(event)
        return session_key in active_sessions

    def session_key_for_source(self, source: object) -> str:
        return self._source_session_key(source)

    def build_inbound_source(
        self,
        conversation_id: str,
        client_message_id: str,
        sender: chat_domain.AuthenticatedSender,
    ) -> hermes_busy.Source:
        build_source_fn: Any = getattr(self, "build_source", None)
        if not callable(build_source_fn):
            msg = "Hermes BasePlatformAdapter missing build_source"
            raise TypeError(msg)
        return build_source_fn(
            chat_id=conversation_id,
            chat_name=conversation_id,
            chat_type="dm",
            user_id=sender.device_id,
            user_name=sender.device_name,
            message_id=client_message_id,
        )

    async def connect(self, *, is_reconnect: bool = False) -> bool:
        del is_reconnect
        connected = await self._apollo_core.connect()
        self._running = connected
        if connected:
            _call_optional(self, "_wire_plugin_handlers")
            _call_optional(self, "_mark_connected")
        return connected

    async def disconnect(self) -> None:
        try:
            await self._apollo_core.disconnect()
        finally:
            self._running = False
            _call_optional(self, "_mark_disconnected")

    async def dispatch_message(
        self,
        message: chat_domain.InboundChatMessage,
    ) -> chat_domain.PendingKind | None:
        host: Any = self
        return await self._apollo_core.dispatch_message(host, message)

    async def cancel_queued(
        self,
        conversation_id: str,
        client_message_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        host: Any = self
        return await self._apollo_core.cancel_queued(
            host, conversation_id, client_message_id, sender=sender
        )

    async def stop_conversation(
        self,
        conversation_id: str,
        *,
        sender: chat_domain.AuthenticatedSender,
    ) -> bool:
        host: Any = self
        return await self._apollo_core.stop_conversation(
            host,
            conversation_id,
            sender=sender,
        )

    async def on_processing_start(self, event: object) -> None:
        await self._apollo_core.on_processing_start(event)

    async def send(
        self,
        chat_id: str,
        content: str,
        reply_to: str | None = None,
        metadata: Mapping[str, object] | None = None,
    ) -> object:
        return await self._apollo_core.send(
            chat_id,
            content,
            reply_to=reply_to,
            metadata=metadata,
        )

    async def send_or_update_status(
        self,
        chat_id: str,
        status_key: str,
        content: str,
        metadata: Mapping[str, object] | None = None,
    ) -> object:
        del status_key
        return await self._apollo_core.send(
            chat_id, content, metadata=metadata, is_status=True
        )

    async def send_document(
        self,
        chat_id: str,
        file_path: str,
        caption: str | None = None,
        file_name: str | None = None,
        **_kwargs: object,
    ) -> object:
        return await self._apollo_core.send_media(
            chat_id, file_path, caption, file_name
        )

    async def send_image_file(
        self,
        chat_id: str,
        image_path: str,
        caption: str | None = None,
        **_kwargs: object,
    ) -> object:
        return await self._apollo_core.send_media(chat_id, image_path, caption)

    async def send_image(
        self,
        chat_id: str,
        image_url: str,
        caption: str | None = None,
        **_kwargs: object,
    ) -> object:
        return await self._apollo_core.send_media(
            chat_id, image_url, caption, inline_image=True
        )

    async def send_video(
        self,
        chat_id: str,
        video_path: str,
        caption: str | None = None,
        **_kwargs: object,
    ) -> object:
        return await self._apollo_core.send_media(chat_id, video_path, caption)

    async def send_voice(
        self,
        chat_id: str,
        audio_path: str,
        caption: str | None = None,
        **_kwargs: object,
    ) -> object:
        return await self._apollo_core.send_media(chat_id, audio_path, caption)

    async def send_clarify(  # noqa: PLR0913, PLR0917 - signature fixed by Hermes BasePlatformAdapter.send_clarify
        self,
        chat_id: str,
        question: str,
        choices: Sequence[object] | None,
        clarify_id: str,
        session_key: str,
        metadata: Mapping[str, object] | None = None,
    ) -> object:
        return await self._apollo_core.send_clarify(
            _ClarifyHookCall(
                chat_id=chat_id,
                question=question,
                choices=choices,
                clarify_id=clarify_id,
                session_key=session_key,
                metadata=metadata,
            ),
        )

    async def retire_clarify_card(self, clarify_id: str, notice: str) -> None:
        await self._apollo_core.retire_clarify_card(clarify_id, notice)

    async def _send_exec_approval_prompt(self, prompt: object) -> object:
        return await self._apollo_core.send_exec_approval_prompt(prompt)

    async def send_model_picker(  # noqa: PLR0913, PLR0917 - signature fixed by Hermes gateway send_model_picker
        self,
        chat_id: str,
        providers: Sequence[object],
        current_model: str,
        current_provider: str,
        session_key: str,
        on_model_selected: Callable[[str, str, str], Awaitable[str | None]],
        metadata: Mapping[str, object] | None = None,
    ) -> object:
        return await self._apollo_core.send_model_picker(
            _ModelPickerHookCall(
                chat_id=chat_id,
                providers=providers,
                current_model=current_model,
                current_provider=current_provider,
                session_key=session_key,
                on_model_selected=on_model_selected,
                metadata=metadata,
            ),
        )

    async def send_choice_picker(  # noqa: PLR0913, PLR0917 - signature fixed by Hermes gateway send_choice_picker
        self,
        chat_id: str,
        title: str,
        choices: Sequence[object],
        session_key: str,
        on_choice_selected: Callable[[str, str], Awaitable[str | None]],
        metadata: Mapping[str, object] | None = None,
    ) -> object:
        return await self._apollo_core.send_choice_picker(
            _ChoicePickerHookCall(
                chat_id=chat_id,
                title=title,
                choices=choices,
                session_key=session_key,
                on_choice_selected=on_choice_selected,
                metadata=metadata,
            ),
        )

    async def send_slash_confirm(  # noqa: PLR0913, PLR0917 - signature fixed by Hermes BasePlatformAdapter.send_slash_confirm
        self,
        chat_id: str,
        title: str,
        message: str,
        session_key: str,
        confirm_id: str,
        metadata: Mapping[str, object] | None = None,
    ) -> object:
        return await self._apollo_core.send_slash_confirm(
            _SlashConfirmHookCall(
                chat_id=chat_id,
                title=title,
                message=message,
                session_key=session_key,
                confirm_id=confirm_id,
                metadata=metadata,
            ),
        )

    async def on_processing_complete(
        self,
        event: object,
        outcome: object,
    ) -> None:
        host: Any = self
        await self._apollo_core.on_processing_complete(host, event, outcome)

    def remove_session_routes(self, session_ids: Sequence[str]) -> None:
        runner = getattr(self, "gateway_runner", None)
        session_store = getattr(runner, "session_store", None)
        remove_fn = getattr(session_store, "remove_by_session_id", None)
        if not callable(remove_fn):
            return
        for session_id in session_ids:
            if session_id:
                remove_fn(session_id)

    async def get_chat_info(self, chat_id: str) -> dict[str, object]:
        return {"name": chat_id, "type": "dm"}


def create_apollo_platform_adapter(
    platform_config: object,
    runtime_factory: Callable[[chat_domain.ChatTurnDispatcher], PlatformAdapterRuntime],
    *,
    symbols: HermesPlatformSymbols | None = None,
) -> object:
    resolved = _load_hermes_symbols(symbols)
    dispatcher_proxy = LateBoundTurnDispatcher()
    core = _ApolloAdapterCore(
        runtime=runtime_factory(dispatcher_proxy),
        symbols=resolved,
        relay_url_override=extract_relay_url_override(platform_config),
    )
    base_adapter_cls = resolved.base_adapter_cls
    platform_value = resolved.platform_factory(plugin_config.PLUGIN_NAME)

    class _ApolloPlatformAdapter(_ApolloAdapterMixin, base_adapter_cls):
        def __init__(self) -> None:
            super().__init__(platform_config, platform_value)
            self._apollo_core = core

    adapter = _ApolloPlatformAdapter()
    dispatcher_proxy.bind(adapter)
    return adapter


async def _wait_until(is_ready: Callable[[], bool], seconds: float) -> bool:
    for _ in range(round(seconds / _POLL_SECONDS)):
        if is_ready():
            return True
        await asyncio.sleep(_POLL_SECONDS)
    return is_ready()


def _call_optional(target: object, method_name: str) -> None:
    method = getattr(target, method_name, None)
    if callable(method):
        method()


def _extract_conversation_id(event: object) -> str | None:
    source = getattr(event, "source", None)
    if source is None:
        return None
    chat_id = getattr(source, "chat_id", None)
    if isinstance(chat_id, str) and chat_id:
        return chat_id
    thread_id = getattr(source, "thread_id", None)
    if isinstance(thread_id, str) and thread_id:
        return thread_id
    return None


def _extract_client_message_id(event: object) -> str | None:
    raw = getattr(event, "message_id", None)
    if isinstance(raw, str) and raw:
        return raw
    return None


def _extract_raw_approval_actions(
    raw_actions: object,
) -> tuple[prompts_domain.RawApprovalAction, ...]:
    if not isinstance(raw_actions, (list, tuple)):
        return ()
    extracted: list[prompts_domain.RawApprovalAction] = []
    for item in raw_actions:
        if (
            not isinstance(item, (list, tuple))
            or len(item) < _APPROVAL_ACTION_TUPLE_LEN
        ):
            continue
        label = str(item[0])
        choice = str(item[1])
        style = str(item[2]) if len(item) >= _APPROVAL_ACTION_WITH_STYLE_LEN else ""
        extracted.append(
            prompts_domain.RawApprovalAction(
                label=label,
                choice=choice,
                style=style,
            ),
        )
    return tuple(extracted)


def _extract_raw_model_picker_models(
    provider_item: dict[str, Any],
    *,
    prompt_bridge: prompts_hermes.HermesPromptBridge,
) -> tuple[prompts_domain.RawModelPickerModel, ...]:
    raw_models = provider_item.get("models")
    if not isinstance(raw_models, (list, tuple)):
        return ()
    models: list[prompts_domain.RawModelPickerModel] = []
    for raw_model in raw_models:
        model_id = str(raw_model or "").strip()
        if not model_id:
            continue
        models.append(
            prompts_domain.RawModelPickerModel(
                model_id=model_id,
                label=model_id,
                usage_badge=prompt_bridge.model_usage_badge(provider_item, model_id),
            ),
        )
    return tuple(models)


def _extract_raw_model_picker_providers(
    raw_providers: Sequence[object],
    *,
    prompt_bridge: prompts_hermes.HermesPromptBridge,
) -> tuple[prompts_domain.RawModelPickerProvider, ...]:
    extracted: list[prompts_domain.RawModelPickerProvider] = []
    for item in raw_providers:
        if not isinstance(item, dict):
            continue
        slug = str(item.get("slug") or "").strip()
        if not slug:
            continue
        name = str(item.get("name") or slug).strip()
        models = _extract_raw_model_picker_models(
            item,
            prompt_bridge=prompt_bridge,
        )
        raw_total = item.get("total_models")
        total_models = (
            raw_total
            if isinstance(raw_total, int) and not isinstance(raw_total, bool)
            else None
        )
        raw_plan_line = item.get("plan_line")
        plan_line = raw_plan_line if isinstance(raw_plan_line, str) else None
        extracted.append(
            prompts_domain.RawModelPickerProvider(
                slug=slug,
                name=name,
                is_current=bool(item.get("is_current", False)),
                total_models=total_models,
                plan_line=plan_line,
                models=models,
            ),
        )
    return tuple(extracted)


def _extract_raw_choice_picker_options(
    raw_choices: Sequence[object],
) -> tuple[prompts_domain.RawChoicePickerOption, ...]:
    extracted: list[prompts_domain.RawChoicePickerOption] = []
    for item in raw_choices:
        if not isinstance(item, dict):
            continue
        value = str(item.get("value") or "").strip()
        if not value:
            continue
        label = str(item.get("label") or value).strip()
        extracted.append(
            prompts_domain.RawChoicePickerOption(
                value=value,
                label=label,
                is_current=bool(item.get("is_current", False)),
            ),
        )
    return tuple(extracted)


def _resolve_send_conversation_id(
    chat_id: str,
    metadata: Mapping[str, object] | None,
) -> str | None:
    if chat_id:
        return chat_id
    if metadata is not None:
        thread_id = metadata.get("thread_id")
        if isinstance(thread_id, str) and thread_id:
            return thread_id
    return None
