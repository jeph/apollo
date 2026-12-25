from __future__ import annotations

import asyncio
import dataclasses
import logging
from collections.abc import Mapping
from typing import TYPE_CHECKING, TypeAlias

from apollo_plugin.chat import conversations
from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.noise import domain as noise_domain
from apollo_plugin.prompts import domain as prompts_domain
from apollo_plugin.prompts import rpc_adapter as prompt_rpc_adapter
from apollo_plugin.push import domain as push_domain
from apollo_plugin.push import service as push_service
from apollo_plugin.relay import domain as relay_domain
from apollo_plugin.rpc import domain as rpc_domain
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine, Sequence

    from apollo_plugin.chat import activity, talk

_LOGGER = logging.getLogger(__name__)
_BROADCAST_DELIVERY_ERRORS = (
    noise_domain.NoiseSessionError,
    relay_domain.RelayTransportError,
    OSError,
    RuntimeError,
)


_Event: TypeAlias = tuple[str, Mapping[str, object]]
_PREVIEW_INTERVAL = 0.5
_ACTIVITY_BATCH_SIZE = 16
_LAG_THRESHOLD_SECONDS = 0.25


@dataclasses.dataclass
class _Preview:
    text: str = ""
    latest: Mapping[str, object] = dataclasses.field(default_factory=dict)
    last_sent: str | None = None
    next_update: float = 0
    pending: asyncio.Task[None] | None = None

    def event(self, now: float) -> _Event:
        self.next_update = now + _PREVIEW_INTERVAL
        self.last_sent = self.text
        return (
            rpc_domain.EVENT_DELTA,
            {
                **self.latest,
                "delta": conversations.message_preview(self.text),
                "reset": True,
            },
        )

    def cancel(self) -> None:
        if self.pending is not None:
            self.pending.cancel()
            self.pending = None


class _SessionSlot:
    def __init__(self, sender: rpc_domain.EventSender) -> None:
        self.sender = sender
        self.lock = asyncio.Lock()
        self.visibility = rpc_domain.SessionVisibility()
        self.previews: dict[str, _Preview] = {}
        self.missed: dict[str, dict[str, Mapping[str, object]]] = {}
        self.deliveries: set[asyncio.Task[None]] = set()
        self.is_lagging = False

    def track(self, delivery: asyncio.Task[None]) -> None:
        self.deliveries.add(delivery)
        delivery.add_done_callback(self._delivered)

    def _delivered(self, delivery: asyncio.Task[None]) -> None:
        self.deliveries.discard(delivery)
        if not self.deliveries:
            self.is_lagging = False

    def clear(self, conversation_id: str) -> None:
        self.missed.pop(conversation_id, None)
        preview = self.previews.pop(conversation_id, None)
        if preview is not None:
            preview.cancel()

    def activity(self, conversation_id: str) -> list[_Event]:
        missed = self.missed.pop(conversation_id, None)
        if missed is None:
            return []
        steps = list(missed.values())
        return [
            (
                rpc_domain.EVENT_ACTIVITY,
                {"steps": steps[index : index + _ACTIVITY_BATCH_SIZE]},
            )
            for index in range(0, len(steps), _ACTIVITY_BATCH_SIZE)
        ]


class SessionEventHub:
    def __init__(
        self,
        *,
        pushes: push_service.PushService | None = None,
        lag_threshold_seconds: float = _LAG_THRESHOLD_SECONDS,
    ) -> None:
        self._pushes = pushes
        self._lag_threshold_seconds = lag_threshold_seconds
        self._slots: list[_SessionSlot] = []
        self._catchup_events_factory: Callable[[], Sequence[_Event]] | None = None
        self._stream_snapshot: Callable[[str], chat_domain.DeltaEvent | None] | None = (
            None
        )
        self._screen_observer: rpc_domain.RequestObserver | None = None
        self._control_observer: rpc_domain.RequestObserver | None = None
        self._screen_requests: set[asyncio.Task[None]] = set()

    def set_screen_observer(self, observer: rpc_domain.RequestObserver) -> None:
        self._screen_observer = observer

    def set_control_observer(self, observer: rpc_domain.RequestObserver) -> None:
        self._control_observer = observer

    def set_catchup_events_factory(
        self,
        factory: Callable[[], Sequence[_Event]],
        *,
        stream_snapshot: Callable[[str], chat_domain.DeltaEvent | None],
    ) -> None:
        self._catchup_events_factory = factory
        self._stream_snapshot = stream_snapshot

    async def register(self, sender: rpc_domain.EventSender) -> None:
        slot = _SessionSlot(sender)
        self._slots.append(slot)
        if self._catchup_events_factory is None:
            return
        events: list[_Event] = []
        for method, params in self._catchup_events_factory():
            events.extend(self._route(slot, method, params))
        await self._deliver(slot, events)

    def _slot(self, sender: rpc_domain.EventSender) -> _SessionSlot | None:
        return next((item for item in self._slots if item.sender is sender), None)

    def unregister(self, sender: rpc_domain.EventSender) -> None:
        slot = self._slot(sender)
        if slot is None:
            return
        self._slots.remove(slot)
        for preview in slot.previews.values():
            preview.cancel()
        for observer in (self._screen_observer, self._control_observer):
            if observer is not None:
                observer.disconnect(sender)

    async def set_visibility(
        self, sender: rpc_domain.EventSender, visibility: rpc_domain.SessionVisibility
    ) -> None:
        slot = self._slot(sender)
        if slot is None or slot.visibility == visibility:
            return
        previous = slot.visibility
        slot.visibility = visibility
        _withdraw(
            self._screen_observer,
            sender,
            previous.screen_conversation_id,
            visibility.screen_conversation_id,
        )
        _withdraw(
            self._control_observer,
            sender,
            previous.controlled_conversation_id,
            visibility.controlled_conversation_id,
        )
        for key in slot.previews.keys() - visibility.previews:
            slot.previews.pop(key).cancel()
        selected = visibility.conversation_id
        if selected is not None and selected in slot.previews:
            slot.previews.pop(selected).cancel()
        events: list[_Event] = []
        if selected is not None and selected != previous.conversation_id:
            events.extend(slot.activity(selected))
            if (
                self._stream_snapshot is not None
                and (delta := self._stream_snapshot(selected)) is not None
            ):
                events.append((rpc_domain.EVENT_DELTA, _delta_payload(delta)))
        for key in visibility.previews - slot.previews.keys():
            if key == selected or self._stream_snapshot is None:
                continue
            delta = self._stream_snapshot(key)
            if delta is not None:
                events.extend(
                    self._route(slot, rpc_domain.EVENT_DELTA, _delta_payload(delta))
                )
        if events:
            await asyncio.create_task(self._deliver(slot, events))

    def notify(self, notice: push_service.Notice) -> str | None:
        if self._pushes is None:
            return None
        return self._pushes.notify(notice, connected=bool(self._slots))

    def acknowledge_read(
        self,
        conversation_id: str,
        through_id: int,
        *,
        individual_ids: tuple[int, ...] = (),
    ) -> None:
        if self._pushes is not None:
            self._pushes.acknowledge_read(
                conversation_id, through_id, individual_ids=individual_ids
            )

    def close_prompt(self, event: prompts_domain.PromptClosedEvent) -> None:
        if self._pushes is None:
            return
        timeout = None
        if event.reason == prompts_domain.PromptCloseReason.TIMED_OUT:
            timeout = {
                prompts_domain.PromptKind.QUESTION: push_domain.Kind.QUESTION_TIMEOUT,
                prompts_domain.PromptKind.APPROVAL: push_domain.Kind.APPROVAL_TIMEOUT,
            }.get(event.kind)
        self._pushes.close_prompt(
            event.conversation_id, event.prompt_id, timeout=timeout
        )

    async def broadcast(
        self,
        method: str,
        params: Mapping[str, object],
    ) -> None:
        batches: list[tuple[_SessionSlot, Sequence[_Event]]] = []
        for slot in self._slots:
            events = self._route(slot, method, params)
            if events:
                batches.append((slot, events))
        await self._deliver_to_all(batches)

    def _screen_slot(self, conversation_id: str) -> _SessionSlot | None:
        showing = [
            slot
            for slot in reversed(self._slots)
            if slot.visibility.screen_conversation_id == conversation_id
        ]
        controllable = (slot for slot in showing if slot.visibility.can_control_phone)
        return next(controllable, showing[0] if showing else None)

    def can_control_phone(self, conversation_id: str) -> bool:
        slot = self._screen_slot(conversation_id)
        return slot is not None and slot.visibility.can_control_phone

    def send_to_screen(
        self, conversation_id: str, method: str, params: Mapping[str, object]
    ) -> rpc_domain.EventSender | None:
        slot = self._screen_slot(conversation_id)
        if slot is None:
            return None
        task = asyncio.create_task(self._deliver(slot, ((method, params),)))
        self._screen_requests.add(task)
        task.add_done_callback(self._screen_requests.discard)
        return slot.sender

    async def broadcast_step_delta(
        self,
        params: Mapping[str, object],
        step: Mapping[str, object],
    ) -> None:
        batches: list[tuple[_SessionSlot, Sequence[_Event]]] = []
        for slot in self._slots:
            if params["conversation_id"] != slot.visibility.conversation_id:
                self._route(slot, rpc_domain.EVENT_STEP, step)
                continue
            batches.append((slot, ((rpc_domain.EVENT_STEP_DELTA, params),)))
        await self._deliver_to_all(batches)

    async def _deliver_to_all(
        self, batches: Sequence[tuple[_SessionSlot, Sequence[_Event]]]
    ) -> None:
        awaited: dict[asyncio.Task[None], _SessionSlot] = {}
        for slot, events in batches:
            delivery = asyncio.create_task(self._deliver(slot, events))
            slot.track(delivery)
            if not slot.is_lagging:
                awaited[delivery] = slot
        if not awaited:
            return
        done, late = await asyncio.wait(awaited, timeout=self._lag_threshold_seconds)
        for delivery in late:
            awaited[delivery].is_lagging = True
        for delivery in done:
            delivery.result()

    def _route(
        self, slot: _SessionSlot, method: str, params: Mapping[str, object]
    ) -> Sequence[_Event]:
        visibility = slot.visibility
        key = params.get("conversation_id")
        if not isinstance(key, str):
            return ((method, params),)
        if method == rpc_domain.EVENT_TURN or (
            method == rpc_domain.EVENT_CONVERSATION
            and params.get("action") == wire_models.WireConversationAction.DELETED
        ):
            slot.clear(key)
        if method == rpc_domain.EVENT_MESSAGE and (
            params.get("role") == wire_models.WireMessageRole.ASSISTANT
            or "activity" in params
        ):
            history = [] if "activity" in params else slot.activity(key)
            slot.clear(key)
            history.append((method, params))
            return history
        if key == visibility.conversation_id or method not in (
            rpc_domain.EVENT_STEP,
            rpc_domain.EVENT_DELTA,
        ):
            return ((method, params),)
        if method == rpc_domain.EVENT_STEP:
            slot.missed.setdefault(key, {})[str(params["step_id"])] = params
            return ()
        if key not in visibility.previews:
            return ()
        return self._preview(slot, key, params)

    def _preview(
        self, slot: _SessionSlot, key: str, params: Mapping[str, object]
    ) -> Sequence[_Event]:
        preview = slot.previews.get(key)
        if preview is None:
            preview = slot.previews[key] = _Preview()
        if params["reset"]:
            preview.text = ""
        remaining = conversations.MAX_PREVIEW_LENGTH + 1 - len(preview.text)
        if remaining <= 0:
            return ()
        preview.text += str(params["delta"])[:remaining]
        preview.latest = params
        if preview.pending is not None or preview.text == preview.last_sent:
            return ()
        now = asyncio.get_running_loop().time()
        if now < preview.next_update:
            preview.pending = asyncio.create_task(self._flush_preview(slot, preview))
            return ()
        return (preview.event(now),)

    async def _flush_preview(self, slot: _SessionSlot, preview: _Preview) -> None:
        loop = asyncio.get_running_loop()
        await asyncio.sleep(preview.next_update - loop.time())
        async with slot.lock:
            preview.pending = None
            if preview.text != preview.last_sent:
                await self._send(slot, [preview.event(loop.time())])

    async def _deliver(self, slot: _SessionSlot, events: Sequence[_Event]) -> None:
        async with slot.lock:
            await self._send(slot, events)

    async def _send(self, slot: _SessionSlot, events: Sequence[_Event]) -> None:
        for method, params in events:
            if slot not in self._slots:
                return
            try:
                await slot.sender.send_event(method, params)
            except _BROADCAST_DELIVERY_ERRORS as exc:
                _LOGGER.warning(
                    "failed to send %s event to a connected device: %s", method, exc
                )
                return


def _withdraw(
    observer: rpc_domain.RequestObserver | None,
    sender: rpc_domain.EventSender,
    previous: str | None,
    current: str | None,
) -> None:
    if observer is None or previous is None or previous == current:
        return
    observer.withdraw(sender)


def _delta_payload(event: chat_domain.DeltaEvent) -> Mapping[str, object]:
    return wire_models.DeltaEventParams(
        conversation_id=event.conversation_id,
        delta=event.delta,
        timestamp_ms=event.timestamp_ms,
        reset=event.reset,
    ).model_dump(mode="json")


class _TaskTimerHandle:
    def __init__(self, task: asyncio.Task[None]) -> None:
        self._task = task

    def cancel(self) -> None:
        self._task.cancel()


class AsyncioDeltaFlushScheduler:
    def __init__(self) -> None:
        self._tasks: set[asyncio.Task[None]] = set()

    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> chat_domain.TimerHandle:
        async def _delayed() -> None:
            if delay_seconds > 0:
                await asyncio.sleep(delay_seconds)
            await callback()

        task = self._spawn(_delayed())
        return _TaskTimerHandle(task)

    def schedule_soon(
        self,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> None:
        self._spawn(callback())

    def close(self) -> None:
        for task in list(self._tasks):
            task.cancel()
        self._tasks.clear()

    def _spawn(self, coro: Coroutine[object, object, None]) -> asyncio.Task[None]:
        task = asyncio.create_task(coro)
        self._tasks.add(task)
        task.add_done_callback(self._on_task_done)
        return task

    def _on_task_done(self, task: asyncio.Task[None]) -> None:
        self._tasks.discard(task)
        if task.cancelled():
            return
        exc = task.exception()
        if exc is not None:
            _LOGGER.warning("Background task failed: %s", exc)


class RpcChatEventPublisher:
    def __init__(
        self, hub: SessionEventHub, *, invalidate: Callable[[str], None] | None = None
    ) -> None:
        self._hub = hub
        self._invalidate = invalidate

    async def publish_turn(self, event: chat_domain.TurnEvent) -> None:
        event_id = None
        if event.status == chat_domain.TurnStatus.FAILED:
            event_id = self._hub.notify(
                push_service.Notice(
                    event.conversation_id,
                    push_domain.Kind.FAILURE,
                    event.error or "Something went wrong",
                )
            )
        wire_payload = wire_models.TurnEventParams(
            event_id=event_id,
            conversation_id=event.conversation_id,
            status=wire_models.WireTurnStatus(event.status.value),
            timestamp_ms=event.timestamp_ms,
            client_message_id=event.client_message_id,
            error=event.error,
        )
        await self._hub.broadcast(
            rpc_domain.EVENT_TURN,
            wire_payload.model_dump(mode="json"),
        )

    async def publish_message(self, event: chat_domain.ChatMessageEvent) -> None:
        if event.pending_kind is not None:
            await self._hub.broadcast(
                rpc_domain.EVENT_PENDING_MESSAGE,
                _pending_payload(event).model_dump(mode="json"),
            )
            return
        if self._invalidate is not None:
            self._invalidate(event.conversation_id)
        event_id = None
        if (
            event.role == chat_domain.MessageRole.ASSISTANT
            and not event.is_failure
            and not event.is_update
        ):
            event_id = self._hub.notify(
                push_service.Notice(
                    event.conversation_id,
                    push_domain.Kind.REPLY,
                    event.content
                    or (event.attachments[0].name if event.attachments else ""),
                    message_id=event.message_id,
                )
            )
        await self._hub.broadcast(
            rpc_domain.EVENT_MESSAGE,
            _message_payload(event, event_id).model_dump(mode="json"),
        )

    async def publish_spoken_lines(self, event: talk.SpokenLinesEvent) -> None:
        payload = wire_models.SpokenLinesEventParams(
            conversation_id=event.conversation_id,
            message_id=event.message_id,
            lines=wire_models.spoken_lines_from_domain(event.lines),
        )
        await self._hub.broadcast(
            rpc_domain.EVENT_SPOKEN_LINES, payload.model_dump(mode="json")
        )

    async def publish_delta(self, event: chat_domain.DeltaEvent) -> None:
        await self._hub.broadcast(rpc_domain.EVENT_DELTA, _delta_payload(event))

    async def publish_step(self, event: activity.StepEvent) -> None:
        wire_payload = _step_event_wire_payload(event.conversation_id, event.step)
        await self._hub.broadcast(
            rpc_domain.EVENT_STEP,
            wire_payload.model_dump(mode="json"),
        )

    async def publish_step_delta(self, event: activity.StepDeltaEvent) -> None:
        wire_payload = wire_models.StepDeltaEventParams(
            conversation_id=event.conversation_id,
            step_id=event.step.step_id,
            delta=event.delta,
        )
        step_payload = _step_event_wire_payload(event.conversation_id, event.step)
        await self._hub.broadcast_step_delta(
            wire_payload.model_dump(mode="json"),
            step_payload.model_dump(mode="json"),
        )

    async def publish_conversation(
        self,
        event: conversations.ConversationEvent,
    ) -> None:
        if self._invalidate is not None:
            self._invalidate(event.conversation_id)
        wire_payload = wire_models.ConversationEventParams(
            conversation_id=event.conversation_id,
            action=wire_models.WireConversationAction(event.action.value),
            timestamp_ms=event.timestamp_ms,
            title=event.title,
            emoji=event.emoji,
            title_source=(
                wire_models.WireTitleSource(event.title_source.value)
                if event.title_source is not None
                else None
            ),
            latest_message_id=event.latest_message_id,
            created_at_ms=event.created_at_ms,
            updated_at_ms=event.updated_at_ms,
        )
        await self._hub.broadcast(
            rpc_domain.EVENT_CONVERSATION,
            wire_payload.model_dump(mode="json"),
        )

    async def publish_conversation_read(
        self, event: conversations.ConversationRead
    ) -> None:
        self._hub.acknowledge_read(event.conversation_id, event.through_id)
        if not event.advanced:
            return
        wire_payload = wire_models.ConversationReadEventParams(
            conversation_id=event.conversation_id, through_id=event.through_id
        )
        await self._hub.broadcast(
            rpc_domain.EVENT_CONVERSATION_READ, wire_payload.model_dump(mode="json")
        )

    async def publish_prompt(self, prompt: prompts_domain.ActivePrompt) -> None:
        wire_payload = _prompt_event_wire_payload(prompt)
        notice = _prompt_notice(prompt)
        if notice is not None:
            wire_payload.event_id = self._hub.notify(notice)
        await self._hub.broadcast(
            rpc_domain.EVENT_PROMPT,
            wire_payload.model_dump(mode="json"),
        )

    async def publish_prompt_closed(
        self,
        event: prompts_domain.PromptClosedEvent,
    ) -> None:
        self._hub.close_prompt(event)
        wire_payload = wire_models.PromptClosedEventParams(
            prompt_id=event.prompt_id,
            conversation_id=event.conversation_id,
            kind=wire_models.WirePromptKind(event.kind.value),
            reason=wire_models.WirePromptCloseReason(event.reason.value),
            timestamp_ms=event.timestamp_ms,
        )
        await self._hub.broadcast(
            rpc_domain.EVENT_PROMPT_CLOSED,
            wire_payload.model_dump(mode="json"),
        )

    def build_catchup_events(
        self,
        snapshots: Sequence[chat_domain.ActiveTurnSnapshot],
        *,
        pending_messages: Sequence[chat_domain.ChatMessageEvent] = (),
        timestamp_ms: int,
    ) -> tuple[tuple[str, dict[str, object]], ...]:
        events: list[tuple[str, dict[str, object]]] = []
        for snapshot in snapshots:
            turn_payload = wire_models.TurnEventParams(
                conversation_id=snapshot.conversation_id,
                status=wire_models.WireTurnStatus.STARTED,
                timestamp_ms=snapshot.started_timestamp_ms,
                client_message_id=snapshot.client_message_id,
            )
            events.append(
                (rpc_domain.EVENT_TURN, turn_payload.model_dump(mode="json")),
            )
            events.extend(
                (
                    rpc_domain.EVENT_MESSAGE,
                    _message_payload(message).model_dump(mode="json"),
                )
                for message in snapshot.guidance
            )
            for step in snapshot.steps:
                step_payload = _step_event_wire_payload(snapshot.conversation_id, step)
                events.append(
                    (rpc_domain.EVENT_STEP, step_payload.model_dump(mode="json")),
                )
            if snapshot.accumulated_text:
                delta_payload = wire_models.DeltaEventParams(
                    conversation_id=snapshot.conversation_id,
                    delta=snapshot.accumulated_text,
                    timestamp_ms=timestamp_ms,
                    reset=True,
                )
                events.append(
                    (rpc_domain.EVENT_DELTA, delta_payload.model_dump(mode="json")),
                )
        events.extend(
            (
                rpc_domain.EVENT_PENDING_MESSAGE,
                _pending_payload(item).model_dump(mode="json"),
            )
            for item in pending_messages
        )
        return tuple(events)


def _message_payload(
    event: chat_domain.ChatMessageEvent, event_id: str | None = None
) -> wire_models.MessageEventParams:
    return wire_models.MessageEventParams(
        activity=wire_models.completed_activity(event.steps),
        event_id=event_id,
        conversation_id=event.conversation_id,
        role=wire_models.WireMessageRole(event.role.value),
        content=event.content,
        timestamp_ms=event.timestamp_ms,
        message_id=event.message_id,
        merged_client_message_ids=list(event.merged_client_message_ids),
        steering_lines=list(event.steering_lines),
        spoken_lines=wire_models.spoken_lines_from_domain(event.spoken_lines),
        attachments=[
            wire_models.attachment_from_domain(item) for item in event.attachments
        ],
        client_message_id=event.client_message_id,
    )


def _pending_payload(
    event: chat_domain.ChatMessageEvent,
) -> wire_models.PendingMessageParams:
    if event.client_message_id is None:
        msg = "Pending messages must have a client ID"
        raise ValueError(msg)
    return wire_models.PendingMessageParams(
        conversation_id=event.conversation_id,
        client_message_id=event.client_message_id,
        text=event.content,
        is_queued=event.pending_kind is chat_domain.PendingKind.QUEUED,
        removed=event.pending_kind is chat_domain.PendingKind.REMOVED,
        attachments=[
            wire_models.attachment_from_domain(item) for item in event.attachments
        ],
    )


def _prompt_notice(prompt: prompts_domain.ActivePrompt) -> push_service.Notice | None:
    if prompt.question is not None:
        return push_service.Notice(
            prompt.conversation_id,
            push_domain.Kind.WAITING,
            prompt.question.question,
            prompt_id=prompt.prompt_id,
        )
    approval = prompt.approval
    if approval is None:
        return None
    body = approval.command
    if approval.reason is not None:
        body = f"{body}\nWhy it was flagged: {approval.reason}"
    return push_service.Notice(
        prompt.conversation_id,
        push_domain.Kind.WAITING,
        body,
        prompt_id=prompt.prompt_id,
        heading="Approval needed",
        approval=_push_approval(prompt.prompt_id, approval),
    )


def _push_approval(
    prompt_id: str, approval: prompts_domain.ApprovalPrompt
) -> push_domain.Approval | None:
    if approval.smart_denied:
        return None
    labels = {action.choice: action.label for action in approval.actions}
    approve = labels.get(prompts_domain.ApprovalDecision.ONCE)
    deny = labels.get(prompts_domain.ApprovalDecision.DENY)
    if approve is None or deny is None:
        return None
    return push_domain.Approval(prompt_id, approve, deny)


def _prompt_event_wire_payload(
    prompt: prompts_domain.ActivePrompt,
) -> wire_models.PromptEventParams:
    return wire_models.pending_prompt_from_domain(
        prompt_rpc_adapter.active_prompt_to_rpc(prompt),
    )


def _step_event_wire_payload(
    conversation_id: str,
    step: activity.ActivityStep,
) -> wire_models.StepEventParams:
    return wire_models.StepEventParams(
        conversation_id=conversation_id,
        step_id=step.step_id,
        kind=wire_models.WireStepKind(step.kind.value),
        status=wire_models.WireStepStatus(step.status.value),
        timestamp_ms=step.timestamp_ms,
        duration_ms=step.duration_ms,
        text=step.text,
        tool_name=step.tool_name,
        arguments=step.arguments,
        result=step.result,
        error=step.error,
    )
