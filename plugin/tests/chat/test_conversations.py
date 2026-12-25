from __future__ import annotations

import asyncio
import dataclasses
import datetime as dt
from typing import TYPE_CHECKING

import pytest
from tests.chat import fakes, read_store, stubs

from apollo_plugin.chat import conversations
from apollo_plugin.chat import domain as chat_domain

if TYPE_CHECKING:
    from collections.abc import Callable, Coroutine


class _FakeScheduler:
    def __init__(self) -> None:
        self.later_entries: list[
            tuple[
                float,
                Callable[[], Coroutine[object, object, None]],
                fakes.ManualTimerHandle,
            ]
        ] = []
        self.soon_callbacks: list[Callable[[], Coroutine[object, object, None]]] = []

    def schedule_later(
        self,
        delay_seconds: float,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> fakes.ManualTimerHandle:
        handle = fakes.ManualTimerHandle()
        self.later_entries.append((delay_seconds, callback, handle))
        return handle

    def schedule_soon(
        self,
        callback: Callable[[], Coroutine[object, object, None]],
    ) -> None:
        self.soon_callbacks.append(callback)

    async def flush_soon(self) -> int:
        ran = 0
        while self.soon_callbacks:
            callback = self.soon_callbacks.pop(0)
            await callback()
            ran += 1
        return ran

    async def fire_next_timer(self, clock: _FakeClock | None = None) -> float | None:
        while self.later_entries:
            delay, callback, handle = self.later_entries.pop(0)
            if handle.cancelled:
                continue
            if clock is not None:
                clock.advance(dt.timedelta(seconds=delay))
            await callback()
            return delay
        return None

    async def fire_until(self, clock: _FakeClock, target: dt.datetime) -> None:
        while clock.now < target:
            delay = await self.fire_next_timer(clock)
            assert delay is not None
            assert delay > 0

    def pending_timer_count(self) -> int:
        return sum(1 for _, _, handle in self.later_entries if not handle.cancelled)


class _FakeClock:
    def __init__(self, start: dt.datetime) -> None:
        self.now = start

    def __call__(self) -> dt.datetime:
        return self.now

    def advance(self, delta: dt.timedelta) -> None:
        self.now = self.now + delta


class _RecordingEventPublisher:
    def __init__(self) -> None:
        self.events: list[conversations.ConversationEvent] = []
        self.reads: list[conversations.ConversationRead] = []

    async def publish_conversation_read(
        self, event: conversations.ConversationRead
    ) -> None:
        self.reads.append(event)

    async def publish_conversation(
        self,
        event: conversations.ConversationEvent,
    ) -> None:
        self.events.append(event)


def _summary(
    conversation_id: str,
    *,
    title: str | None = None,
    is_title_final: bool = False,
    latest_message_id: int = 1,
    updated_at_ms: int = 1_700_000_000_000,
) -> conversations.ConversationSummary:
    return conversations.ConversationSummary(
        conversation_id=conversation_id,
        title=title,
        is_title_final=is_title_final,
        latest_message_id=latest_message_id,
        latest_message_preview="",
        updated_at_ms=updated_at_ms,
    )


class TestConversationTitleValidation:
    def test_should_trim_collapse_whitespace_and_allow_unicode_at_max_length(
        self,
    ) -> None:
        assert (
            conversations.validate_conversation_title("  NAS   cleanup 🚀\n日本語  ")
            == "NAS cleanup 🚀 日本語"
        )
        exact_max = "é" * conversations.MAX_TITLE_LENGTH
        assert conversations.validate_conversation_title(exact_max) == exact_max

    @pytest.mark.parametrize(
        "bad_title",
        [
            "",
            "   \t\n  ",
            "\u200b\ufeff",
            "bad\x00title",
            "x" * (conversations.MAX_TITLE_LENGTH + 1),
        ],
    )
    def test_should_reject_empty_control_or_overlong_titles(
        self,
        bad_title: str,
    ) -> None:
        with pytest.raises(chat_domain.InvalidChatParamsError):
            conversations.validate_conversation_title(bad_title)


class TestConversationSyncRenameDelete:
    async def test_should_clear_only_the_deleted_chat_even_when_a_read_is_in_flight(
        self,
    ) -> None:
        original = _summary("trip", latest_message_id=8)
        other = _summary("other", latest_message_id=12)
        store = fakes.MemoryConversationStore({"trip": original, "other": other})
        reads = read_store.MemoryReadStore()
        reads.advance("other", 10)
        service = conversations.ConversationService(
            dataclasses.replace(
                stubs.conversation_dependencies(
                    store=store,
                    event_publisher=_RecordingEventPublisher(),
                    clock=_FakeClock(dt.datetime(2026, 12, 12, tzinfo=dt.UTC)),
                    scheduler=_FakeScheduler(),
                ),
                reads=reads,
            )
        )
        store.get_gate = asyncio.Event()
        store.get_started = asyncio.Event()
        reading = asyncio.create_task(service.read_conversation("trip", 8))
        await store.get_started.wait()
        deleting = asyncio.create_task(service.delete_conversation("trip"))
        store.get_gate.set()
        await asyncio.gather(reading, deleting)
        store.items["trip"] = original
        assert await service.sync_conversations() == (
            dataclasses.replace(other, last_read_message_id=10),
            original,
        )

    async def test_should_sync_conversations_and_skip_polling_for_settled_titles(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore(
            {
                "conv-llm": _summary(
                    "conv-llm",
                    title="Model Title",
                    is_title_final=True,
                    latest_message_id=12,
                    updated_at_ms=2_000,
                ),
                "conv-user": _summary(
                    "conv-user",
                    title="My Custom Name",
                    is_title_final=True,
                    latest_message_id=5,
                    updated_at_ms=1_000,
                ),
            },
        )
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            ),
        )

        synced = await service.sync_conversations()

        assert synced == (
            _summary(
                "conv-llm",
                title="Model Title",
                is_title_final=True,
                latest_message_id=12,
                updated_at_ms=2_000,
            ),
            _summary(
                "conv-user",
                title="My Custom Name",
                is_title_final=True,
                latest_message_id=5,
                updated_at_ms=1_000,
            ),
        )
        service.on_turn_started("conv-llm")
        service.on_turn_started("conv-user")
        assert scheduler.pending_timer_count() == 0

    async def test_should_rename_conversation_cancel_polling_and_emit_updated_event(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore(
            {
                "conv-1": _summary(
                    "conv-1",
                    title="Instant slice",
                    is_title_final=False,
                    latest_message_id=4,
                    updated_at_ms=1_700_000_005_000,
                ),
            },
        )
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            ),
        )

        service.on_turn_started("conv-1")
        assert scheduler.pending_timer_count() == 1

        result = await service.rename_conversation("conv-1", "  Weekend   NAS plan 🚀 ")

        assert result == "Weekend NAS plan 🚀"
        assert scheduler.pending_timer_count() == 0
        assert publisher.events == [
            conversations.ConversationEvent(
                conversation_id="conv-1",
                action=conversations.ConversationEventAction.UPDATED,
                title="Weekend NAS plan 🚀",
                latest_message_id=4,
                updated_at_ms=1_700_000_005_000,
                timestamp_ms=chat_domain.datetime_to_epoch_ms(clock.now),
            ),
        ]
        service.on_turn_started("conv-1")
        assert scheduler.pending_timer_count() == 0

    async def test_should_delete_conversation_emit_deleted_event_and_clear_state(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        cleared: list[str] = []
        store = fakes.MemoryConversationStore(
            {
                "conv-del": _summary(
                    "conv-del",
                    title="Old thread",
                    is_title_final=True,
                ),
            },
        )
        service = conversations.ConversationService(
            dataclasses.replace(
                stubs.conversation_dependencies(
                    store=store,
                    event_publisher=publisher,
                    clock=clock,
                    scheduler=scheduler,
                ),
                on_conversation_deleted=cleared.append,
            ),
        )

        service.on_turn_completed("conv-del")
        deleted = await service.delete_conversation("conv-del")
        await scheduler.flush_soon()
        assert store.get_calls == []
        assert scheduler.pending_timer_count() == 0
        missing = await service.delete_conversation("conv-del")

        assert deleted
        assert not missing
        assert cleared == ["conv-del"]
        assert publisher.events == [
            conversations.ConversationEvent(
                conversation_id="conv-del",
                action=conversations.ConversationEventAction.DELETED,
                timestamp_ms=chat_domain.datetime_to_epoch_ms(clock.now),
            ),
        ]

    async def test_should_reject_deleting_conversation_with_active_turn(self) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore({"conv-busy": _summary("conv-busy")})
        service = conversations.ConversationService(
            dataclasses.replace(
                stubs.conversation_dependencies(
                    store=store,
                    event_publisher=publisher,
                    clock=clock,
                    scheduler=scheduler,
                ),
                is_turn_active=lambda cid: cid == "conv-busy",
            ),
        )

        with pytest.raises(conversations.ConversationConflictError):
            await service.delete_conversation("conv-busy")

        assert "conv-busy" in store.items
        assert publisher.events == []


class TestTitlePollingLifecycle:
    async def test_should_poll_during_turn_emit_created_then_llm_updated_and_stop(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore()
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            ),
            polling_config=conversations.TitlePollingConfig(
                poll_interval=dt.timedelta(seconds=1),
                post_turn_window=dt.timedelta(seconds=5),
            ),
        )

        service.on_turn_started("conv-new")
        assert scheduler.pending_timer_count() == 1

        store.items["conv-new"] = _summary(
            "conv-new",
            title="Free up space on NAS",
            is_title_final=False,
            latest_message_id=1,
            updated_at_ms=2_000,
        )
        clock.advance(dt.timedelta(seconds=1))
        delay = await scheduler.fire_next_timer()
        assert delay == 1.0
        assert len(publisher.events) == 1
        assert publisher.events[0] == conversations.ConversationEvent(
            conversation_id="conv-new",
            action=conversations.ConversationEventAction.UPDATED,
            title="Free up space on NAS",
            latest_message_id=1,
            updated_at_ms=2_000,
            timestamp_ms=chat_domain.datetime_to_epoch_ms(clock.now),
        )
        assert scheduler.pending_timer_count() == 1

        clock.advance(dt.timedelta(seconds=1))
        await scheduler.fire_next_timer()
        assert len(publisher.events) == 1

        store.items["conv-new"] = _summary(
            "conv-new",
            title="NAS Cleanup Plan",
            is_title_final=True,
            latest_message_id=2,
            updated_at_ms=3_000,
        )
        clock.advance(dt.timedelta(seconds=1))
        await scheduler.fire_next_timer()
        assert len(publisher.events) == 2
        assert publisher.events[1] == conversations.ConversationEvent(
            conversation_id="conv-new",
            action=conversations.ConversationEventAction.UPDATED,
            title="NAS Cleanup Plan",
            latest_message_id=2,
            updated_at_ms=3_000,
            timestamp_ms=chat_domain.datetime_to_epoch_ms(clock.now),
        )
        assert scheduler.pending_timer_count() == 0

        service.on_turn_completed("conv-new")
        service.on_turn_started("conv-new")
        assert scheduler.pending_timer_count() == 0
        assert not scheduler.soon_callbacks

    async def test_should_catch_deferred_llm_title_and_stop_when_window_expires(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore(
            {
                "conv-fast": _summary(
                    "conv-fast",
                    title="Instant slice",
                    is_title_final=False,
                    latest_message_id=1,
                ),
                "conv-stuck": _summary(
                    "conv-stuck",
                    title="Never upgraded",
                    is_title_final=False,
                    latest_message_id=1,
                ),
            },
        )
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            ),
            polling_config=conversations.TitlePollingConfig(
                poll_interval=dt.timedelta(seconds=1),
                post_turn_window=dt.timedelta(seconds=5),
            ),
        )

        service.on_turn_started("conv-fast")
        service.on_turn_completed("conv-fast")
        assert await scheduler.flush_soon() == 1
        assert publisher.events[-1].action is (
            conversations.ConversationEventAction.UPDATED
        )
        assert scheduler.pending_timer_count() == 1

        store.items["conv-fast"] = _summary(
            "conv-fast",
            title="Deferred Model Title",
            is_title_final=True,
            latest_message_id=2,
        )
        clock.advance(dt.timedelta(seconds=1))
        await scheduler.fire_next_timer()
        assert publisher.events[-1].title == "Deferred Model Title"
        assert scheduler.pending_timer_count() == 0

        service.on_turn_started("conv-stuck")
        service.on_turn_completed("conv-stuck")
        deadline = clock.now + dt.timedelta(seconds=5)
        await scheduler.flush_soon()
        await scheduler.fire_until(clock, deadline)
        assert clock.now == deadline
        assert scheduler.pending_timer_count() == 0

    async def test_should_back_off_and_publish_a_title_generated_after_ten_seconds(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        initial = _summary(
            "conv-late",
            title="Draft",
            is_title_final=False,
        )
        store = fakes.MemoryConversationStore({"conv-late": initial})
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            )
        )
        await service.sync_conversations()
        service.on_turn_completed("conv-late")
        await scheduler.flush_soon()
        late = clock.now + dt.timedelta(seconds=15)
        assert await scheduler.fire_next_timer(clock) == 1
        await scheduler.fire_until(clock, late)
        assert len(store.get_calls) < 10

        store.items["conv-late"] = dataclasses.replace(
            initial,
            title="Storage plan",
            is_title_final=True,
            latest_message_id=98,
        )
        await scheduler.fire_next_timer(clock)

        assert publisher.events == [
            conversations.ConversationEvent(
                conversation_id="conv-late",
                action=conversations.ConversationEventAction.UPDATED,
                title="Storage plan",
                latest_message_id=98,
                updated_at_ms=initial.updated_at_ms,
                timestamp_ms=chat_domain.datetime_to_epoch_ms(clock.now),
            )
        ]
        assert scheduler.pending_timer_count() == 0

    async def test_should_restart_fast_polling_for_a_new_turn_during_backoff(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore()
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            )
        )
        service.on_turn_completed("conv-next")
        await scheduler.flush_soon()
        await scheduler.fire_until(clock, clock.now + dt.timedelta(seconds=7))

        service.on_turn_started("conv-next")
        assert await scheduler.fire_next_timer(clock) == 1
        assert scheduler.pending_timer_count() == 1
        service.on_turn_completed("conv-next")
        service.on_turn_started("conv-next")
        await scheduler.flush_soon()
        assert scheduler.pending_timer_count() == 1
        assert await scheduler.fire_next_timer(clock) == 1
        service.close()
        assert scheduler.pending_timer_count() == 0

    async def test_should_broadcast_once_when_sync_finds_a_final_title_during_a_poll(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        initial = _summary(
            "conv-sync",
            title="A title",
            is_title_final=False,
        )
        store = fakes.MemoryConversationStore({"conv-sync": initial})
        store.get_started = asyncio.Event()
        store.get_gate = asyncio.Event()
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            )
        )
        await service.sync_conversations()
        service.on_turn_started("conv-sync")
        poll = asyncio.create_task(scheduler.fire_next_timer())
        await store.get_started.wait()
        final = dataclasses.replace(
            initial,
            title="Final title",
            is_title_final=True,
            latest_message_id=21,
            latest_message_preview="Done",
        )
        store.items["conv-sync"] = final

        assert await service.sync_conversations() == (final,)
        store.get_gate.set()
        await poll
        assert await service.sync_conversations() == (final,)
        service.on_turn_completed("conv-sync")
        assert publisher.events == [
            conversations.ConversationEvent(
                conversation_id="conv-sync",
                action=conversations.ConversationEventAction.UPDATED,
                title=final.title,
                latest_message_id=21,
                updated_at_ms=final.updated_at_ms,
                timestamp_ms=chat_domain.datetime_to_epoch_ms(clock.now),
            )
        ]
        assert not scheduler.soon_callbacks
        assert scheduler.pending_timer_count() == 0

    async def test_should_recheck_immediately_when_a_turn_ends_during_a_poll(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore()
        store.get_started = asyncio.Event()
        store.get_gate = asyncio.Event()
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            )
        )
        service.on_turn_started("conv-finishing")
        poll = asyncio.create_task(scheduler.fire_next_timer(clock))
        await store.get_started.wait()
        final = _summary(
            "conv-finishing",
            title="Latest title",
            is_title_final=True,
        )
        store.items["conv-finishing"] = final

        service.on_turn_completed("conv-finishing")
        store.get_gate.set()
        await poll
        await scheduler.flush_soon()

        assert publisher.events == [
            conversations.ConversationEvent(
                conversation_id="conv-finishing",
                action=conversations.ConversationEventAction.UPDATED,
                title=final.title,
                latest_message_id=final.latest_message_id,
                updated_at_ms=final.updated_at_ms,
                timestamp_ms=chat_domain.datetime_to_epoch_ms(clock.now),
            )
        ]
        assert scheduler.pending_timer_count() == 0

    async def test_should_ignore_stale_inflight_poll_after_user_rename(self) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore(
            {
                "conv-race": _summary(
                    "conv-race",
                    title="Derived",
                    is_title_final=False,
                ),
            },
        )
        store.get_started = asyncio.Event()
        store.get_gate = asyncio.Event()
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            ),
        )

        service.on_turn_started("conv-race")
        poll_task = asyncio.create_task(scheduler.fire_next_timer())
        await store.get_started.wait()

        await service.rename_conversation("conv-race", "User Wins")
        store.get_gate.set()
        await poll_task

        assert len(publisher.events) == 1
        assert publisher.events[0].title == "User Wins"
        assert scheduler.pending_timer_count() == 0

    async def test_should_publish_the_title_after_hermes_refused_a_delete(self) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore()
        store.delete_error = conversations.ConversationConflictError("busy")
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            ),
        )
        service.on_turn_started("trip")

        with pytest.raises(conversations.ConversationConflictError):
            await service.delete_conversation("trip")
        store.items["trip"] = _summary("trip", title="Trip", is_title_final=True)
        await scheduler.fire_next_timer(clock)

        assert [event.title for event in publisher.events] == ["Trip"]

    async def test_should_not_publish_a_title_polled_while_the_chat_is_deleted(
        self,
    ) -> None:
        clock = _FakeClock(dt.datetime(2026, 12, 12, 10, 0, tzinfo=dt.UTC))
        scheduler = _FakeScheduler()
        publisher = _RecordingEventPublisher()
        store = fakes.MemoryConversationStore(
            {"trip": _summary("trip", title="Trip", is_title_final=True)}
        )
        store.get_started = asyncio.Event()
        store.get_gate = asyncio.Event()
        store.delete_gate = asyncio.Event()
        service = conversations.ConversationService(
            stubs.conversation_dependencies(
                store=store,
                event_publisher=publisher,
                clock=clock,
                scheduler=scheduler,
            ),
        )
        service.on_turn_started("trip")
        polling = asyncio.create_task(scheduler.fire_next_timer(clock))
        await store.get_started.wait()

        deleting = asyncio.create_task(service.delete_conversation("trip"))
        await asyncio.sleep(0)
        store.get_gate.set()
        await asyncio.sleep(0)
        store.delete_gate.set()
        await asyncio.gather(polling, deleting)

        assert [event.action for event in publisher.events] == [
            conversations.ConversationEventAction.DELETED
        ]
        assert scheduler.pending_timer_count() == 0
