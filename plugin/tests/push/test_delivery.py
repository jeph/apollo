from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import itertools
from typing import TYPE_CHECKING

import pytest

from apollo_plugin.chat import conversations, event_broadcaster
from apollo_plugin.chat import domain as chat
from apollo_plugin.credentials import domain as credentials
from apollo_plugin.inbox import domain as inbox
from apollo_plugin.inbox import rpc_adapter as inbox_rpc
from apollo_plugin.prompts import domain as prompts
from apollo_plugin.push import domain, preview, service

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine, Mapping


@dataclasses.dataclass
class _Timer:
    delay: float
    callback: Callable[[], Coroutine[object, object, None]]
    cancelled: bool = False

    def cancel(self) -> None:
        self.cancelled = True


class _Scheduler:
    def __init__(self) -> None:
        self.timers: list[_Timer] = []

    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> _Timer:
        timer = _Timer(delay_seconds, callback)
        self.timers.append(timer)
        return timer

    def schedule_soon(
        self, callback: Callable[[], Coroutine[object, object, None]]
    ) -> None:
        self.schedule_later(0, callback)

    async def advance(self, seconds: float = service.ACK_SECONDS) -> None:
        for timer in self.timers.copy():
            timer.delay -= seconds
            if timer.delay <= 0:
                self.timers.remove(timer)
                if not timer.cancelled:
                    await timer.callback()


def _device(name: str, key: int) -> credentials.PairedDevice:
    return credentials.PairedDevice(
        device_id=f"device-{name}",
        name=name,
        shared_secret=bytes(32),
        preview_key=bytes([key]) * 32,
        paired_at=dt.datetime(2026, 1, 1, tzinfo=dt.UTC),
        push_grant=name,
    )


class _Devices:
    def __init__(self) -> None:
        self.devices: tuple[credentials.PairedDevice, ...] = (
            _device("phone", 1),
            _device("tablet", 2),
        )

    def list_devices(self) -> tuple[credentials.PairedDevice, ...]:
        return self.devices

    def clear_push_grant(self, device: credentials.PairedDevice) -> bool:
        if device not in self.devices:
            return False
        self.devices = tuple(
            dataclasses.replace(d, push_grant=None) if d == device else d
            for d in self.devices
        )
        return True


class _Screen:
    def __init__(self) -> None:
        self.events: list[Mapping[str, object]] = []

    async def send_event(self, method: str, params: Mapping[str, object]) -> None:
        del method
        self.events.append(params)


async def _title(conversation_id: str) -> str:
    return f"Thread {conversation_id}"


class _Harness:
    def __init__(self) -> None:
        self.devices = _Devices()
        self.scheduler = _Scheduler()
        self.sent: list[domain.Push] = []
        self.results: dict[str, domain.Delivery] = {}
        ids = itertools.count()
        self.pushes = service.PushService(
            service.Dependencies(
                devices=self.devices,
                cipher=preview.PreviewCipher(bytes),
                send=self.send,
                title=_title,
                scheduler=self.scheduler,
                next_id=lambda: str(next(ids)),
            )
        )
        self.hub = event_broadcaster.SessionEventHub(pushes=self.pushes)
        self.publisher = event_broadcaster.RpcChatEventPublisher(self.hub)

    async def send(self, push: domain.Push) -> domain.Delivery:
        self.sent.append(push)
        return self.results.get(push.grant, domain.Delivery.SENT)

    async def question(self) -> None:
        await self.publisher.publish_prompt(
            prompts.ActivePrompt(
                "q1",
                "thread",
                prompts.PromptKind.QUESTION,
                100,
                question=prompts.QuestionPrompt("When?"),
            )
        )

    async def expire(self) -> None:
        await self.publisher.publish_prompt_closed(
            prompts.PromptClosedEvent(
                "q1",
                "thread",
                prompts.PromptKind.QUESTION,
                prompts.PromptCloseReason.TIMED_OUT,
                200,
            )
        )


class TestNotifications:
    def test_should_suppress_only_the_event_acknowledged_by_one_screen(self) -> None:
        async def scenario() -> None:
            app = _Harness()
            phone = _Screen()
            tablet = _Screen()
            await app.hub.register(phone)
            await app.hub.register(tablet)
            await app.question()
            await app.publisher.publish_message(
                chat.ChatMessageEvent(
                    "second", chat.MessageRole.ASSISTANT, "Another reply", 101
                )
            )
            await app.scheduler.advance(1)
            assert not app.sent
            assert phone.events == tablet.events
            event_id = tablet.events[0]["event_id"]
            assert isinstance(event_id, str)
            app.pushes.acknowledge(event_id)
            app.pushes.acknowledge(event_id)
            await app.scheduler.advance()
            await app.expire()
            await app.scheduler.advance()
            assert [(p.grant, p.kind, p.conversation_id) for p in app.sent] == [
                ("phone", domain.Kind.REPLY, "second"),
                ("tablet", domain.Kind.REPLY, "second"),
            ]
            assert app.sent[0].preview != app.sent[1].preview

        asyncio.run(scenario())

    def test_should_cancel_only_persisted_replies_through_the_read_message(
        self,
    ) -> None:
        async def scenario() -> None:
            app = _Harness()
            await app.hub.register(_Screen())
            app.devices.devices = (_device("phone", 1),)
            await app.question()
            for conversation_id, message_id in (
                ("thread", 4),
                ("thread", 7),
                ("thread", 9),
                ("other", 3),
                ("thread", None),
            ):
                await app.publisher.publish_message(
                    chat.ChatMessageEvent(
                        conversation_id,
                        chat.MessageRole.ASSISTANT,
                        f"Reply {message_id}",
                        101,
                        message_id=message_id,
                    )
                )
            await app.publisher.publish_conversation_read(
                conversations.ConversationRead("thread", 7, advanced=True)
            )
            await app.scheduler.advance()

            assert [(p.kind, p.conversation_id) for p in app.sent] == [
                (domain.Kind.WAITING, "thread"),
                (domain.Kind.REPLY, "thread"),
                (domain.Kind.REPLY, "other"),
                (domain.Kind.REPLY, "thread"),
            ]

        asyncio.run(scenario())

    def test_should_keep_a_newer_reply_pending_when_an_older_read_is_retried(
        self,
    ) -> None:
        async def scenario() -> None:
            app = _Harness()
            screen = _Screen()
            await app.hub.register(screen)
            await app.publisher.publish_message(
                chat.ChatMessageEvent(
                    "thread", chat.MessageRole.ASSISTANT, "New reply", 101, message_id=8
                )
            )
            await app.publisher.publish_conversation_read(
                conversations.ConversationRead("thread", 7, advanced=False)
            )
            await app.scheduler.advance()

            assert [(p.grant, p.kind) for p in app.sent] == [
                ("phone", domain.Kind.REPLY),
                ("tablet", domain.Kind.REPLY),
            ]

        asyncio.run(scenario())

    @pytest.mark.parametrize("message_id", [None, 12])
    def test_should_still_accept_an_event_ack_for_a_reply(
        self, message_id: int | None
    ) -> None:
        async def scenario() -> None:
            app = _Harness()
            screen = _Screen()
            await app.hub.register(screen)
            await app.publisher.publish_message(
                chat.ChatMessageEvent(
                    "thread",
                    chat.MessageRole.ASSISTANT,
                    "Ready",
                    101,
                    message_id=message_id,
                )
            )
            event_id = screen.events[0]["event_id"]
            assert isinstance(event_id, str)
            app.pushes.acknowledge(event_id)
            await app.scheduler.advance()
            assert app.sent == []

        asyncio.run(scenario())

    def test_should_replace_only_a_successfully_delivered_waiting_push(self) -> None:
        async def scenario() -> None:
            app = _Harness()
            app.results["tablet"] = domain.Delivery.FAILED
            await app.question()
            await app.scheduler.advance(0)
            assert [p.kind for p in app.sent] == [
                domain.Kind.WAITING,
                domain.Kind.WAITING,
            ]
            app.sent.clear()
            await app.expire()
            await app.scheduler.advance(0)
            assert app.sent == [
                domain.Push(
                    "device-phone",
                    "phone",
                    "thread",
                    domain.Kind.QUESTION_TIMEOUT,
                    None,
                )
            ]

        asyncio.run(scenario())

    def test_should_use_current_grants_and_retire_only_dead_ones(self) -> None:
        async def scenario() -> None:
            app = _Harness()
            await app.hub.register(_Screen())
            await app.publisher.publish_message(
                chat.ChatMessageEvent(
                    "thread",
                    chat.MessageRole.ASSISTANT,
                    "The request failed",
                    99,
                    is_failure=True,
                )
            )
            await app.publisher.publish_turn(
                chat.TurnEvent(
                    "thread", chat.TurnStatus.FAILED, 100, error="Invalid configuration"
                )
            )
            app.devices.devices = (_device("rotated", 3), _device("tablet", 2))
            app.results["tablet"] = domain.Delivery.UNREGISTERED
            app.results["rotated"] = domain.Delivery.FAILED
            await app.scheduler.advance()
            assert [(p.grant, p.kind) for p in app.sent] == [
                ("rotated", domain.Kind.FAILURE),
                ("tablet", domain.Kind.FAILURE),
            ]
            assert [d.push_grant for d in app.devices.devices] == ["rotated", None]

        asyncio.run(scenario())

    def test_should_skip_updates_user_messages_and_streams(self) -> None:
        async def scenario() -> None:
            app = _Harness()
            await app.publisher.publish_message(
                chat.ChatMessageEvent("thread", chat.MessageRole.USER, "hello", 100)
            )
            await app.publisher.publish_delta(chat.DeltaEvent("thread", "hello", 102))
            await app.publisher.publish_turn(
                chat.TurnEvent("thread", chat.TurnStatus.FINISHED, 103)
            )
            card = inbox.InboxCard(1, "Server", "Maintenance", 104)
            await inbox_rpc.InboxEventPublisher(app.hub).publish(
                (card, dataclasses.replace(card, is_read=True))
            )
            await app.scheduler.advance(0)
            assert [(p.grant, p.kind, p.conversation_id) for p in app.sent] == [
                ("phone", domain.Kind.INBOX, "inbox"),
                ("tablet", domain.Kind.INBOX, "inbox"),
            ]

        asyncio.run(scenario())

    @pytest.mark.parametrize(
        "reason",
        [
            prompts.PromptCloseReason.TIMED_OUT,
            prompts.PromptCloseReason.ANSWERED,
            prompts.PromptCloseReason.CANCELLED,
        ],
    )
    def test_should_cancel_pending_alert_when_prompt_closes(
        self, reason: prompts.PromptCloseReason
    ) -> None:
        async def scenario() -> None:
            app = _Harness()
            await app.hub.register(_Screen())
            await app.question()
            await app.publisher.publish_prompt_closed(
                prompts.PromptClosedEvent(
                    "q1", "thread", prompts.PromptKind.QUESTION, reason, 102
                )
            )
            await app.scheduler.advance()
            assert app.sent == []

        asyncio.run(scenario())
