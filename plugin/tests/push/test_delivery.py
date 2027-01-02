from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
import itertools
import json
from typing import TYPE_CHECKING

import pytest
from cryptography.hazmat.primitives.ciphers import aead
from tests.chat import fakes, hermes_store, stubs

from apollo_plugin.chat import (
    conversations,
    event_broadcaster,
    hermes_conversation_store,
    message_store,
    sqlalchemy_store,
)
from apollo_plugin.chat import domain as chat
from apollo_plugin.credentials import domain as credentials
from apollo_plugin.inbox import domain as inbox
from apollo_plugin.inbox import rpc_adapter as inbox_rpc
from apollo_plugin.inbox import sqlalchemy_store as inbox_storage
from apollo_plugin.prompts import domain as prompts
from apollo_plugin.push import domain, preview, rpc_adapter, service
from apollo_plugin.rpc import domain as rpc
from apollo_plugin.shared import base64url
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Awaitable, Callable, Coroutine, Iterator, Mapping

    import sqlalchemy


class _Scheduler(fakes.ManualScheduler):
    def schedule_soon(
        self, callback: Callable[[], Coroutine[object, object, None]]
    ) -> None:
        self.schedule_later(0, callback)

    async def advance(self, seconds: float = service.ACK_SECONDS) -> None:
        for timer in self.delayed.copy():
            timer.delay -= seconds
            if timer.delay <= 0:
                self.delayed.remove(timer)
                if not timer.cancelled:
                    await timer.callback()


def _device(name: str, key: int) -> credentials.PairedDevice:
    return credentials.PairedDevice(
        device_id=f"device-{name}",
        name=name,
        shared_secret=bytes(32),
        preview_key=bytes([key]) * 32,
        paired_at=dt.datetime(2026, 1, 1, tzinfo=dt.UTC),
        last_seen_at=dt.datetime(2026, 1, 1, tzinfo=dt.UTC),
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
    def __init__(self, *, title: Callable[[str], Awaitable[str]] = _title) -> None:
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
                title=title,
                scheduler=self.scheduler,
                next_id=lambda: str(next(ids)),
            )
        )
        self.hub = event_broadcaster.SessionEventHub(pushes=self.pushes)
        self.publisher = event_broadcaster.RpcChatEventPublisher(
            self.hub, invalidate=lambda _id: None
        )

    async def send(self, push: domain.Push) -> domain.Delivery:
        self.sent.append(push)
        return self.results.get(push.grant, domain.Delivery.SENT)

    async def reply(
        self, message_id: int | None, conversation_id: str = "thread"
    ) -> None:
        await self.publisher.publish_message(
            chat.ChatMessageEvent(
                conversation_id,
                chat.MessageRole.ASSISTANT,
                f"Reply {message_id}",
                101,
                message_id=message_id,
            )
        )

    async def read(self, through_id: int, *, advanced: bool = True) -> None:
        await self.publisher.publish_conversation_read(
            conversations.ConversationRead("thread", through_id, advanced=advanced)
        )

    async def question(self, prompt_id: str = "q1") -> None:
        await self.publisher.publish_prompt(
            prompts.ActivePrompt(
                prompt_id,
                "thread",
                prompts.PromptKind.QUESTION,
                100,
                question=prompts.QuestionPrompt(f"{prompt_id}?"),
            )
        )

    def take_bodies(self) -> list[object]:
        bodies: list[object] = []
        for push in self.sent:
            if push.device_id != "device-phone":
                continue
            if push.preview is None:
                bodies.append(push.kind.value)
                continue
            envelope = base64url.decode(push.preview)
            plain = aead.ChaCha20Poly1305(bytes([1]) * 32).decrypt(
                envelope[:12],
                envelope[12:],
                f"apollo.push.v1:thread:{push.kind}".encode(),
            )
            bodies.append(json.loads(plain)["body"])
        self.sent.clear()
        return bodies

    async def expire(self, prompt_id: str = "q1") -> None:
        await self.publisher.publish_prompt_closed(
            prompts.PromptClosedEvent(
                prompt_id,
                "thread",
                prompts.PromptKind.QUESTION,
                prompts.PromptCloseReason.TIMED_OUT,
            )
        )


class _SlowRelay(_Harness):
    def __init__(self) -> None:
        super().__init__()
        self.started = asyncio.Event()
        self.release = asyncio.Event()

    async def send(self, push: domain.Push) -> domain.Delivery:
        if push.kind == domain.Kind.REPLY:
            self.started.set()
            await self.release.wait()
        return await super().send(push)


@pytest.fixture(name="app_inbox")
def _app_inbox(tmp_path: pathlib.Path) -> Iterator[tuple[_Harness, inbox.InboxService]]:
    app = _Harness()
    engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "inbox.db")

    async def conversation_exists(_conversation_id: str) -> bool:
        return False

    try:
        sqlalchemy_db.initialize_schema(engine, now_ms=lambda: 0)
        store = inbox_storage.SqlAlchemyInboxStore(engine)
        yield (
            app,
            inbox.InboxService(
                store=store,
                publish=inbox_rpc.InboxEventPublisher(app.hub, store).publish,
                conversation_exists=conversation_exists,
                now_ms=lambda: 100,
            ),
        )
    finally:
        engine.dispose()


class TestInboxDismissals:
    async def test_should_dismiss_delivered_cards_without_suppressing_future_arrivals(
        self, app_inbox: tuple[_Harness, inbox.InboxService]
    ) -> None:
        app, cards = app_inbox
        cards.deliver(title=None, content="Daily")
        await cards.publish_arrivals()
        await app.scheduler.advance()
        await cards.mark_read(2**63 - 1)
        await app.scheduler.advance()
        cards.deliver(title=None, content="New report")
        await cards.publish_arrivals()
        await app.scheduler.advance()
        assert [
            (p.grant, p.kind, p.conversation_id, p.message_id) for p in app.sent
        ] == [
            ("phone", domain.Kind.INBOX, "inbox", 1),
            ("tablet", domain.Kind.INBOX, "inbox", 1),
            ("phone", domain.Kind.READ, "inbox", 1),
            ("tablet", domain.Kind.READ, "inbox", 1),
            ("phone", domain.Kind.INBOX, "inbox", 2),
            ("tablet", domain.Kind.INBOX, "inbox", 2),
        ]

    async def test_should_cancel_only_read_cards_while_alerts_are_pending(
        self, app_inbox: tuple[_Harness, inbox.InboxService]
    ) -> None:
        app, cards = app_inbox
        await app.hub.register(_Screen())
        first = cards.deliver(title=None, content="First")
        cards.deliver(title=None, content="Second")
        third = cards.deliver(title=None, content="Third")
        await cards.publish_arrivals()
        await app.reply(1)
        await cards.mark_read(first.card_id)
        async with cards.reply_to(third.card_id, "new-thread"):
            pass
        await app.scheduler.advance()
        assert [(p.kind, p.message_id) for p in app.sent] == [
            (domain.Kind.INBOX, 2),
            (domain.Kind.INBOX, 2),
            (domain.Kind.REPLY, 1),
            (domain.Kind.REPLY, 1),
        ]

    async def test_should_defer_range_dismissal_until_an_unread_gap_closes(
        self, app_inbox: tuple[_Harness, inbox.InboxService]
    ) -> None:
        app, cards = app_inbox
        first = cards.deliver(title=None, content="First")
        second = cards.deliver(title=None, content="Second")
        cards.deliver(title=None, content="Third")
        await cards.publish_arrivals()
        await app.scheduler.advance()
        app.sent.clear()
        async with cards.reply_to(second.card_id, "new-thread"):
            pass
        await app.scheduler.advance()
        assert app.sent == []
        await cards.mark_read(first.card_id)
        await app.scheduler.advance()
        assert app.sent == [
            domain.Push("device-phone", "phone", "inbox", domain.Kind.READ, None, 2),
            domain.Push("device-tablet", "tablet", "inbox", domain.Kind.READ, None, 2),
        ]


class TestReplyDismissals:
    async def test_should_dismiss_only_delivered_history_ids_read_on_another_device(
        self, tmp_path: pathlib.Path, engine: sqlalchemy.Engine
    ) -> None:
        app = _Harness()
        messages = message_store.SqlAlchemyMessageStore(engine)
        threads = hermes_conversation_store.HermesConversationStore(
            tmp_path,
            messages=messages,
            persistence=hermes_store.persistence(hermes_store.Sessions([])),
            route_cleaner=stubs.UNUSED,
        )
        service = conversations.ConversationService(
            dataclasses.replace(
                stubs.conversation_dependencies(
                    store=threads,
                    event_publisher=app.publisher,
                    clock=lambda: dt.datetime(2026, 1, 1, tzinfo=dt.UTC),
                    scheduler=app.scheduler,
                ),
                reads=sqlalchemy_store.SqlAlchemyConversationReadStore(engine),
            )
        )

        try:
            for role, text in (
                (chat.MessageRole.USER, "Question"),
                (chat.MessageRole.ASSISTANT, "First"),
                (chat.MessageRole.ASSISTANT, "Second"),
            ):
                saved = messages.save(chat.ChatMessageEvent("thread", role, text, 100))
                await app.publisher.publish_message(saved)
            updated = messages.save(
                dataclasses.replace(saved, content="Second with file", is_update=True)
            )
            await app.publisher.publish_message(updated)
            await app.scheduler.advance()
            assert [(item.grant, item.message_id) for item in app.sent] == [
                ("phone", 2),
                ("tablet", 2),
                ("phone", 3),
                ("tablet", 3),
            ]
            app.sent.clear()
            await service.read_conversation("thread", 2)
            await app.scheduler.advance()
            (summary,) = await service.sync_conversations()
            assert (summary.last_read_message_id, summary.latest_message_id) == (2, 3)
            assert [(item.grant, item.kind, item.message_id) for item in app.sent] == [
                ("phone", domain.Kind.READ, 2),
                ("tablet", domain.Kind.READ, 2),
            ]
            await service.read_conversation("thread", 3)
            await service.read_conversation("thread", 1)
            await app.scheduler.advance()
            (summary,) = await service.sync_conversations()
            assert (summary.last_read_message_id, summary.latest_message_id) == (3, 3)
            assert [item.message_id for item in app.sent] == [2, 2, 3, 3]
        finally:
            service.close()

    async def test_should_clear_only_covered_replies_once_per_device(self) -> None:
        app = _Harness()
        await app.reply(4)
        await app.reply(7)
        await app.reply(11)
        await app.reply(3, "other")
        await app.scheduler.advance()
        assert [(p.grant, p.message_id) for p in app.sent] == [
            ("phone", 4),
            ("tablet", 4),
            ("phone", 7),
            ("tablet", 7),
            ("phone", 11),
            ("tablet", 11),
            ("phone", 3),
            ("tablet", 3),
        ]
        app.sent.clear()

        await app.read(4)
        await app.read(7)
        await app.scheduler.advance()
        await app.read(7, advanced=False)
        await app.read(10)
        await app.scheduler.advance()
        await app.read(12)
        await app.scheduler.advance()

        assert app.sent == [
            domain.Push("device-phone", "phone", "thread", domain.Kind.READ, None, 7),
            domain.Push("device-tablet", "tablet", "thread", domain.Kind.READ, None, 7),
            domain.Push("device-phone", "phone", "thread", domain.Kind.READ, None, 12),
            domain.Push(
                "device-tablet", "tablet", "thread", domain.Kind.READ, None, 12
            ),
        ]

    async def test_should_skip_failed_deliveries_revoked_and_replaced_grants(
        self,
    ) -> None:
        app = _Harness()
        app.devices.devices += (_device("revoked", 3), _device("failed", 4))
        app.results["failed"] = domain.Delivery.FAILED
        await app.reply(6)
        await app.scheduler.advance()
        app.sent.clear()
        app.results.clear()

        await app.read(6)
        app.devices.devices = (
            _device("phone", 1),
            dataclasses.replace(_device("tablet", 2), push_grant="rotated"),
            _device("failed", 4),
            _device("new", 5),
        )
        await app.scheduler.advance()

        assert app.sent == [
            domain.Push("device-phone", "phone", "thread", domain.Kind.READ, None, 6)
        ]

    async def test_should_suppress_a_reply_read_while_preparing_its_preview(
        self,
    ) -> None:
        started = asyncio.Event()
        release = asyncio.Event()

        async def load_title(conversation_id: str) -> str:
            started.set()
            await release.wait()
            return conversation_id

        app = _Harness(title=load_title)
        await app.reply(42)
        preparing = asyncio.create_task(app.scheduler.advance())
        await started.wait()
        await app.read(42)
        release.set()
        await preparing
        await app.scheduler.advance()

        assert app.sent == []

    async def test_should_finish_the_read_while_a_reply_is_in_flight_then_clear_it(
        self,
    ) -> None:
        app = _SlowRelay()
        app.results["tablet"] = domain.Delivery.FAILED
        await app.reply(42)
        sending = asyncio.create_task(app.scheduler.advance())
        await app.started.wait()

        await app.read(42)
        dismissing = asyncio.create_task(app.scheduler.advance())
        app.release.set()
        await asyncio.gather(sending, dismissing)

        assert [(p.kind, p.grant, p.message_id) for p in app.sent] == [
            (domain.Kind.REPLY, "phone", 42),
            (domain.Kind.REPLY, "tablet", 42),
            (domain.Kind.READ, "phone", 42),
        ]

    async def test_should_retry_only_outstanding_dismissals_after_reconnecting(
        self,
    ) -> None:
        app = _Harness()
        await app.reply(5)
        await app.scheduler.advance()
        app.results["tablet"] = domain.Delivery.FAILED
        await app.read(5)
        await app.scheduler.advance()
        app.sent.clear()
        app.results.clear()

        app.pushes.retry_dismissals()
        await app.scheduler.advance()
        app.pushes.retry_dismissals()
        await app.scheduler.advance()

        assert app.sent == [
            domain.Push("device-tablet", "tablet", "thread", domain.Kind.READ, None, 5)
        ]

    async def test_should_skip_suppressed_and_unnumbered_replies_and_prompts(
        self,
    ) -> None:
        app = _Harness()
        screen = _Screen()
        await app.hub.register(screen)
        await app.reply(12)
        event_id = screen.events[0]["event_id"]
        assert isinstance(event_id, str)
        app.pushes.acknowledge(event_id)
        await app.reply(None)
        await app.question()
        await app.scheduler.advance()
        app.sent.clear()

        await app.read(12)
        await app.reply(12)
        await app.scheduler.advance()

        assert app.sent == []


def _action(decision: prompts.ApprovalDecision, label: str) -> prompts.ApprovalAction:
    return prompts.ApprovalAction(label, decision, prompts.PromptActionStyle.SECONDARY)


_ALLOW_ONCE = _action(prompts.ApprovalDecision.ONCE, "Allow Once")
_ALWAYS = _action(prompts.ApprovalDecision.ALWAYS, "Always Allow")
_DENY = _action(prompts.ApprovalDecision.DENY, "Deny")


class TestApprovalNotifications:
    def _preview(self, approval: prompts.ApprovalPrompt) -> object:
        app = _Harness()
        app.devices.devices = (_device("phone", 1),)

        async def scenario() -> None:
            await app.publisher.publish_prompt(
                prompts.ActivePrompt(
                    "approval:7",
                    "chat",
                    prompts.PromptKind.APPROVAL,
                    100,
                    approval=approval,
                )
            )
            await app.scheduler.advance()

        asyncio.run(scenario())
        (push,) = app.sent
        assert push.kind == domain.Kind.WAITING
        assert push.preview is not None
        envelope = base64url.decode(push.preview)
        return json.loads(
            aead.ChaCha20Poly1305(bytes([1]) * 32).decrypt(
                envelope[:12], envelope[12:], b"apollo.push.v1:chat:waiting"
            )
        )

    def test_should_say_approval_is_needed_and_offer_both_answers(self) -> None:
        shown = self._preview(
            prompts.ApprovalPrompt(
                "computer_use: click element #33",
                reason="controls the desktop",
                actions=(_ALLOW_ONCE, _ALWAYS, _DENY),
            )
        )

        assert shown == {
            "title": "Approval needed · Thread chat",
            "body": (
                "computer_use: click element #33\n"
                "Why it was flagged: controls the desktop"
            ),
            "approval": {
                "prompt_id": "approval:7",
                "approve_label": "Allow Once",
                "deny_label": "Deny",
            },
        }

    @pytest.mark.parametrize(
        "approval",
        [
            prompts.ApprovalPrompt(
                "rm -rf ~", actions=(_ALLOW_ONCE, _DENY), smart_denied=True
            ),
            prompts.ApprovalPrompt("rm -rf ~", actions=(_DENY,)),
            prompts.ApprovalPrompt("rm -rf ~", actions=(_ALLOW_ONCE,)),
        ],
        ids=["smart-denied", "deny-only", "without-deny"],
    )
    def test_should_leave_restricted_approvals_to_the_app(
        self, approval: prompts.ApprovalPrompt
    ) -> None:
        assert self._preview(approval) == {
            "title": "Approval needed · Thread chat",
            "body": "rm -rf ~",
        }


class TestNotifications:
    async def test_should_suppress_only_the_event_acknowledged_by_one_screen(
        self,
    ) -> None:
        app = _Harness()
        phone = _Screen()
        tablet = _Screen()
        await app.hub.register(phone)
        await app.hub.register(tablet)
        await app.question()
        await app.publisher.publish_message(
            chat.ChatMessageEvent(
                "second",
                chat.MessageRole.ASSISTANT,
                "Another reply",
                101,
                message_id=3,
            )
        )
        await app.scheduler.advance(1)
        assert not app.sent
        assert phone.events == tablet.events
        event_id = tablet.events[0]["event_id"]
        assert isinstance(event_id, str)
        await app.hub.acknowledge_notice(event_id)
        await app.hub.acknowledge_notice(event_id)
        assert phone.events[2:] == [{"event_id": event_id}]
        await app.scheduler.advance()
        await app.expire()
        await app.scheduler.advance()
        assert [(p.grant, p.kind, p.conversation_id) for p in app.sent] == [
            ("phone", domain.Kind.REPLY, "second"),
            ("tablet", domain.Kind.REPLY, "second"),
        ]
        assert app.sent[0].preview != app.sent[1].preview

    async def test_should_not_notify_about_a_reply_that_the_user_cut_off(self) -> None:
        app = _Harness()
        screen = _Screen()
        await app.hub.register(screen)

        await app.publisher.publish_message(
            chat.ChatMessageEvent(
                "thread",
                chat.MessageRole.ASSISTANT,
                "Take the",
                101,
                message_id=8,
                is_unfinished=True,
            )
        )
        await app.scheduler.advance()

        assert app.sent == []
        assert [event["is_unfinished"] for event in screen.events] == [True]

    @pytest.mark.parametrize("in_turn", [True, False])
    async def test_should_never_notify_about_a_status(self, *, in_turn: bool) -> None:
        app = _Harness()
        screen = _Screen()
        await app.hub.register(screen)
        await app.hub.set_visibility(
            screen, rpc.SessionVisibility(frozenset({"thread"}))
        )
        chats = chat.ChatService(
            dataclasses.replace(
                stubs.CHAT,
                event_publisher=app.publisher,
                flush_scheduler=app.scheduler,
                clock=lambda: dt.datetime(2026, 1, 1, tzinfo=dt.UTC),
            )
        )
        if in_turn:
            await chats.on_turn_started("thread")

        await chats.on_status("thread", "💭 Hindsight — recalled relevant memory")
        await app.scheduler.advance()
        await app.scheduler.advance()

        assert app.sent == []
        assert "Hindsight" in str(screen.events[-1])
        assert screen.events[-1].get("event_id") is None

    async def test_should_cancel_only_persisted_replies_through_the_read_message(
        self,
    ) -> None:
        app = _Harness()
        await app.hub.register(_Screen())
        app.devices.devices = (_device("phone", 1),)
        await app.question()
        for conversation_id, message_id in (
            ("thread", 4),
            ("thread", 7),
            ("thread", 9),
            ("other", 3),
        ):
            await app.reply(message_id, conversation_id)
        await app.read(7)
        await app.scheduler.advance()

        assert [(p.kind, p.conversation_id) for p in app.sent] == [
            (domain.Kind.WAITING, "thread"),
            (domain.Kind.REPLY, "thread"),
            (domain.Kind.REPLY, "other"),
        ]

    async def test_should_keep_a_newer_reply_pending_when_an_older_read_is_retried(
        self,
    ) -> None:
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

    async def test_should_accept_an_event_ack_for_a_reply(self) -> None:
        app = _Harness()
        screen = _Screen()
        await app.hub.register(screen)
        await app.publisher.publish_message(
            chat.ChatMessageEvent(
                "thread",
                chat.MessageRole.ASSISTANT,
                "Ready",
                101,
                message_id=12,
            )
        )
        event_id = screen.events[0]["event_id"]
        assert isinstance(event_id, str)
        app.pushes.acknowledge(event_id)
        await app.scheduler.advance()
        assert app.sent == []

    async def test_should_replace_only_a_successfully_delivered_waiting_push(
        self,
    ) -> None:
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

    async def test_should_use_current_grants_and_retire_only_dead_ones(self) -> None:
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
                "thread", chat.TurnStatus.FAILED, error="Invalid configuration"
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

    async def test_should_skip_updates_user_messages_and_streams(self) -> None:
        app = _Harness()
        await app.publisher.publish_message(
            chat.ChatMessageEvent("thread", chat.MessageRole.USER, "hello", 100)
        )
        await app.publisher.publish_delta(chat.DeltaEvent("thread", "hello"))
        await app.publisher.publish_turn(
            chat.TurnEvent("thread", chat.TurnStatus.FINISHED)
        )
        await app.scheduler.advance(0)
        assert app.sent == []

    @pytest.mark.parametrize(
        "reason",
        [
            prompts.PromptCloseReason.TIMED_OUT,
            prompts.PromptCloseReason.ANSWERED,
            prompts.PromptCloseReason.CANCELLED,
        ],
    )
    async def test_should_cancel_pending_alert_when_prompt_closes(
        self, reason: prompts.PromptCloseReason
    ) -> None:
        app = _Harness()
        await app.hub.register(_Screen())
        await app.question()
        await app.publisher.publish_prompt_closed(
            prompts.PromptClosedEvent(
                "q1", "thread", prompts.PromptKind.QUESTION, reason
            )
        )
        await app.scheduler.advance()
        assert app.sent == []

    async def test_should_show_the_oldest_waiting_prompt_then_the_next(self) -> None:
        app = _Harness()
        await app.question("first")
        await app.question("second")
        await app.scheduler.advance(0)
        assert app.take_bodies() == ["first?"]

        await app.expire("first")
        await app.scheduler.advance(0)
        assert app.take_bodies() == ["second?"]

        await app.expire("second")
        await app.scheduler.advance(0)
        assert app.take_bodies() == ["question_timeout"]

    async def test_should_not_show_a_next_prompt_that_already_closed(self) -> None:
        app = _Harness()
        await app.question("first")
        await app.question("second")
        await app.scheduler.advance(0)
        app.sent.clear()

        await app.expire("second")
        await app.scheduler.advance(0)
        assert app.sent == []

        await app.expire("first")
        await app.scheduler.advance(0)
        assert app.take_bodies() == ["question_timeout"]

    async def test_should_remind_of_the_oldest_prompt_when_another_opens_later(
        self,
    ) -> None:
        app = _Harness()
        await app.question("first")
        await app.scheduler.advance(0)
        app.sent.clear()

        await app.question("second")
        await app.scheduler.advance(0)

        assert app.take_bodies() == ["first?"]


class _Caller:
    """The phone with a Live call in the thread."""

    def __init__(self, app: _Harness) -> None:
        self._app = app
        self._observer = rpc_adapter.TellingObserver(
            app.hub, app.pushes, "device-phone"
        )
        self._session = _Screen()

    async def connect(self) -> None:
        self._session = _Screen()
        await self._observer.register(self._session)

    async def tell(self, conversation_id: str | None = "thread") -> None:
        await self._observer.set_visibility(
            self._session,
            rpc.SessionVisibility(
                frozenset({"thread"}),
                frozenset(),
                telling_conversation_id=conversation_id,
            ),
        )

    def disconnect(self) -> None:
        self._observer.unregister(self._session)

    def leave_unread(self, number: int = 0) -> None:
        self._app.pushes.leave_unread(
            "device-phone", str(self._session.events[number]["event_id"])
        )


async def _call(app: _Harness) -> _Caller:
    caller = _Caller(app)
    await caller.connect()
    await caller.tell()
    return caller


def _sent_to(app: _Harness, device: str) -> list[domain.Kind]:
    return [push.kind for push in app.sent if push.device_id == f"device-{device}"]


class TestLiveCalls:
    async def test_should_only_notify_other_devices_of_what_the_voice_tells(
        self,
    ) -> None:
        app = _Harness()
        await _call(app)

        await app.reply(1)
        await app.scheduler.advance(120)
        assert _sent_to(app, "phone") == []
        assert _sent_to(app, "tablet") == [domain.Kind.REPLY]

        await app.read(1)
        await app.scheduler.advance(120)
        assert _sent_to(app, "phone") == []
        assert _sent_to(app, "tablet") == [domain.Kind.REPLY, domain.Kind.READ]

    @pytest.mark.parametrize("seconds_until_clear", [0, 1, 60])
    async def test_should_notify_once_of_what_the_voice_left_unread(
        self, seconds_until_clear: float
    ) -> None:
        app = _Harness()
        caller = await _call(app)
        await app.reply(1)
        await app.reply(2)
        await app.scheduler.advance(seconds_until_clear)

        caller.leave_unread()
        await app.scheduler.advance()
        await app.scheduler.advance()
        assert app.take_bodies() == ["Reply 1"]

        await caller.tell(None)
        await app.scheduler.advance()
        await app.scheduler.advance()
        assert app.take_bodies() == ["Reply 2"]

    async def test_should_notify_of_everything_unread_once_the_call_ends(self) -> None:
        app = _Harness()
        caller = await _call(app)
        await app.reply(1)
        await app.reply(2)
        await app.question()
        await app.publisher.publish_turn(
            chat.TurnEvent("thread", chat.TurnStatus.FAILED)
        )
        await app.scheduler.advance(60)
        await app.read(1)

        await caller.tell(None)
        await app.scheduler.advance()
        await app.scheduler.advance(60)

        assert _sent_to(app, "phone") == [
            domain.Kind.REPLY,
            domain.Kind.WAITING,
            domain.Kind.FAILURE,
        ]
        assert _sent_to(app, "tablet").count(domain.Kind.WAITING) == 1

    async def test_should_notify_of_what_was_held_when_the_app_dies(self) -> None:
        app = _Harness()
        caller = await _call(app)
        await app.reply(1)
        await app.scheduler.advance()

        caller.disconnect()
        await app.reply(2)
        await app.scheduler.advance(service.RECONNECT_SECONDS - 1)
        assert app.take_bodies() == []

        await app.scheduler.advance()
        await app.scheduler.advance()
        assert app.take_bodies() == ["Reply 1", "Reply 2"]
        await app.reply(3)
        await app.scheduler.advance()
        assert app.take_bodies() == ["Reply 3"]

    @pytest.mark.parametrize("is_loss_known_first", [True, False])
    async def test_should_keep_holding_for_an_app_that_reconnects_in_time(
        self, *, is_loss_known_first: bool
    ) -> None:
        app = _Harness()
        before = await _call(app)
        await app.reply(1)
        await app.scheduler.advance()

        if is_loss_known_first:
            before.disconnect()
            await app.scheduler.advance(service.RECONNECT_SECONDS - 1)
        after = await _call(app)
        if not is_loss_known_first:
            before.disconnect()
        await app.scheduler.advance(60)
        await app.scheduler.advance(60)
        assert app.take_bodies() == []

        await after.tell(None)
        await app.scheduler.advance()
        assert app.take_bodies() == ["Reply 1"]

    async def test_should_notify_as_usual_of_what_the_voice_never_tells(self) -> None:
        app = _Harness()
        caller = _Caller(app)
        await caller.connect()
        await app.reply(1)
        await caller.tell()

        await app.reply(2, conversation_id="other")
        await app.scheduler.advance()

        assert [
            (push.conversation_id, push.message_id)
            for push in app.sent
            if push.device_id == "device-phone"
        ] == [("thread", 1), ("other", 2)]

    async def test_should_not_notify_of_a_prompt_that_was_dealt_with_in_the_call(
        self,
    ) -> None:
        app = _Harness()
        caller = await _call(app)
        await app.question("first")
        await app.scheduler.advance()
        await app.question("second")
        await app.scheduler.advance()

        await app.expire("first")
        await app.scheduler.advance()
        assert app.take_bodies() == []

        await caller.tell(None)
        await app.scheduler.advance()
        await app.scheduler.advance()
        assert _sent_to(app, "tablet") == []
        assert app.take_bodies() == ["second?"]
