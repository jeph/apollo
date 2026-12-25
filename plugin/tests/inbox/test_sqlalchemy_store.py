from __future__ import annotations

import asyncio
import concurrent.futures
import dataclasses
from typing import TYPE_CHECKING, TypeAlias

import pytest
from sqlalchemy import exc as sa_exc

from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.inbox import sqlalchemy_store
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterator

_Stores: TypeAlias = tuple[
    sqlalchemy_store.SqlAlchemyInboxStore,
    sqlalchemy_store.SqlAlchemyInboxStore,
]


@pytest.fixture(name="stores")
def _stores(tmp_path: pathlib.Path) -> Iterator[_Stores]:
    db_path = tmp_path / "apollo.db"
    first = sqlalchemy_db.create_sqlite_engine(db_path)
    second = sqlalchemy_db.create_sqlite_engine(db_path)
    try:
        sqlalchemy_db.initialize_schema(first, now_ms=lambda: 0)
        yield (
            sqlalchemy_store.SqlAlchemyInboxStore(first),
            sqlalchemy_store.SqlAlchemyInboxStore(second),
        )
    finally:
        first.dispose()
        second.dispose()


class TestSqlAlchemyInboxStore:
    def test_should_report_unavailable_storage_when_the_schema_is_missing(
        self,
        tmp_path: pathlib.Path,
    ) -> None:
        engine = sqlalchemy_db.create_sqlite_engine(tmp_path / "empty.db")
        try:
            store = sqlalchemy_store.SqlAlchemyInboxStore(engine)
            with pytest.raises(inbox_domain.InboxUnavailableError):
                store.list_cards()
        finally:
            engine.dispose()

    def test_should_start_with_an_empty_inbox_and_zero_cursor(
        self,
        stores: _Stores,
    ) -> None:
        reader, _ = stores

        assert reader.latest_id() == 0
        assert reader.list_cards() == ()
        assert reader.changes(after_revision=0, limit=1) == ()
        assert reader.get(1) is None

    def test_should_share_cards_in_insertion_order_across_engines(
        self,
        stores: _Stores,
    ) -> None:
        gateway, sender = stores
        first = gateway.add(
            title="Résumé",
            content="更新\n#1",
            created_at_ms=1_700_000_000_123,
        )
        cursor = gateway.latest_id()
        second = sender.add(title=None, content="Earlier clock", created_at_ms=100)
        third = gateway.add(title=None, content="Same clock", created_at_ms=100)

        assert first == inbox_domain.InboxCard(
            card_id=first.card_id,
            title="Résumé",
            content="更新\n#1",
            created_at_ms=1_700_000_000_123,
            is_read=False,
            conversation_id=None,
        )
        assert 0 < first.card_id == cursor < second.card_id < third.card_id
        assert sender.get(first.card_id) == first
        assert sender.latest_id() == third.card_id
        assert sender.list_cards() == (first, second, third)
        assert gateway.list_cards(after_id=cursor) == (second, third)
        assert gateway.list_cards(after_id=third.card_id) == ()

    def test_should_assign_distinct_revisions_to_concurrent_reads_and_arrivals(
        self, stores: _Stores
    ) -> None:
        gateway, sender = stores
        first = gateway.add(title=None, content="First", created_at_ms=100)
        ((cursor, _),) = gateway.changes(after_revision=0, limit=1)

        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as worker:
            pending = worker.submit(
                sender.add, title=None, content="Next", created_at_ms=100
            )
            gateway.mark_read(first.card_id)
            second = pending.result()

        changes = gateway.changes(after_revision=cursor, limit=3)
        assert {card for _, card in changes} == {
            dataclasses.replace(first, is_read=True),
            second,
        }
        assert cursor < changes[0][0] < changes[1][0]
        assert sender.changes(after_revision=cursor, limit=3) == changes

    def test_should_page_only_the_latest_revision_for_each_changed_card(
        self, stores: _Stores
    ) -> None:
        gateway, sender = stores
        first = sender.add(title=None, content="First", created_at_ms=500)
        second = gateway.add(title=None, content="Second", created_at_ms=500)
        third = sender.add(title=None, content="Third", created_at_ms=100)
        read_first = dataclasses.replace(first, is_read=True)
        read_second = dataclasses.replace(second, is_read=True)
        gateway.mark_read(second.card_id)

        page = sender.changes(after_revision=0, limit=2)
        cursor = page[-1][0]
        sender.mark_read(second.card_id)
        tail = gateway.changes(after_revision=cursor, limit=2)

        assert tuple(card for _, card in page) == (third, read_first)
        assert tuple(card for _, card in tail) == (read_second,)
        assert 0 < page[0][0] < cursor < tail[0][0]
        assert sender.changes(after_revision=tail[0][0], limit=2) == ()

    def test_should_resend_an_already_paged_card_when_its_reply_changes(
        self, stores: _Stores
    ) -> None:
        gateway, sender = stores
        report = sender.add(title=None, content="Report", created_at_ms=100)
        ((arrival, _),) = gateway.changes(after_revision=0, limit=1)
        linked = gateway.mark_replied(report.card_id, "thread-1")
        ((reply, replied_card),) = sender.changes(after_revision=arrival, limit=1)
        alert = sender.add(title=None, content="Alert", created_at_ms=100)
        gateway.unlink_conversation("thread-1")

        changes = sender.changes(after_revision=reply, limit=3)

        assert replied_card == linked
        assert tuple(card for _, card in changes) == (
            alert,
            dataclasses.replace(report, is_read=True),
        )
        assert 0 < arrival < reply < changes[0][0] < changes[1][0]

    def test_should_only_return_newly_read_cards_through_the_seen_id(
        self,
        stores: _Stores,
    ) -> None:
        gateway, sender = stores
        first = sender.add(title=None, content="First", created_at_ms=500)
        middle = sender.add(title=None, content="Replied", created_at_ms=400)
        last = sender.add(title=None, content="Last seen", created_at_ms=300)
        replied = gateway.mark_replied(middle.card_id, "thread-1")
        through_id = gateway.latest_id()
        pending = sender.add(title=None, content="Just arrived", created_at_ms=200)
        read_first = dataclasses.replace(first, is_read=True)
        read_last = dataclasses.replace(last, is_read=True)

        changed = gateway.mark_read(through_id)

        assert changed == (read_first, read_last)
        assert sender.mark_read(through_id) == ()
        assert sender.list_cards() == (read_first, replied, read_last, pending)

    def test_should_link_a_reply_and_mark_only_that_card_read(
        self,
        stores: _Stores,
    ) -> None:
        gateway, sender = stores
        earlier = sender.add(title=None, content="Earlier", created_at_ms=100)
        original = "Cronjob Response: Daily\n(job_id: abc)\n-------------\n\nReport"
        card = sender.add(
            title="Daily",
            content="Report",
            created_at_ms=200,
            raw_content=original,
        )
        expected = inbox_domain.InboxCard(
            card_id=card.card_id,
            title="Daily",
            content="Report",
            created_at_ms=200,
            raw_content=original,
            is_read=True,
            conversation_id="thread-1",
        )

        linked = gateway.mark_replied(card.card_id, "thread-1")

        assert linked == expected
        assert sender.get_by_conversation("thread-1") == expected
        assert sender.list_cards() == (earlier, expected)

    def test_should_preserve_the_first_reply_when_another_writer_links_the_card(
        self,
        stores: _Stores,
    ) -> None:
        first, second = stores
        card = first.add(title=None, content="Report", created_at_ms=100)
        linked = first.mark_replied(card.card_id, "thread-1")

        with pytest.raises(sa_exc.NoResultFound):
            second.mark_replied(card.card_id, "thread-2")

        assert second.get(card.card_id) == linked

    def test_should_keep_the_first_link_if_another_card_claims_the_same_thread(
        self,
        stores: _Stores,
    ) -> None:
        first, second = stores
        report = first.add(title=None, content="Report", created_at_ms=100)
        alert = second.add(title=None, content="Alert", created_at_ms=200)
        linked = first.mark_replied(report.card_id, "thread-1")
        before = second.changes(after_revision=0, limit=2)

        with pytest.raises(sa_exc.IntegrityError):
            second.mark_replied(alert.card_id, "thread-1")

        assert second.list_cards() == (linked, alert)
        assert first.changes(after_revision=0, limit=2) == before

    def test_should_unlink_only_the_deleted_thread_and_leave_its_card_read(
        self,
        stores: _Stores,
    ) -> None:
        gateway, sender = stores
        report = sender.add(title=None, content="Report", created_at_ms=100)
        alert = sender.add(title=None, content="Alert", created_at_ms=200)
        gateway.mark_replied(report.card_id, "thread-1")
        other = gateway.mark_replied(alert.card_id, "thread-2")
        expected = dataclasses.replace(report, is_read=True)

        updated = gateway.unlink_conversation("thread-1")

        assert updated == expected
        assert sender.get_by_conversation("thread-1") is None
        assert sender.unlink_conversation("thread-1") is None
        assert sender.list_cards() == (expected, other)


def _inbox(
    gateway: inbox_domain.InboxStore, published: list[inbox_domain.InboxCard]
) -> inbox_domain.InboxService:
    async def publish(cards: tuple[inbox_domain.InboxCard, ...]) -> None:
        published.extend(cards)

    async def conversation_exists(_conversation_id: str) -> bool:
        return False

    return inbox_domain.InboxService(
        store=gateway,
        publish=publish,
        conversation_exists=conversation_exists,
        now_ms=lambda: 100,
    )


class TestInboxService:
    def test_should_resume_a_burst_of_arrivals_on_the_next_poll(
        self, stores: _Stores
    ) -> None:
        gateway, sender = stores
        published: list[inbox_domain.InboxCard] = []
        inbox = _inbox(gateway, published)
        burst = [
            sender.add(title=None, content=str(index), created_at_ms=100)
            for index in range(inbox_domain.ARRIVAL_BATCH_SIZE + 1)
        ]

        asyncio.run(inbox.publish_arrivals())
        assert published == burst[:-1]
        asyncio.run(inbox.publish_arrivals())
        assert published == burst

    def test_should_sync_without_raw_content_or_consuming_live_arrivals(
        self, stores: _Stores
    ) -> None:
        gateway, sender = stores
        published: list[inbox_domain.InboxCard] = []
        inbox = _inbox(gateway, published)
        card = sender.add(
            title="Daily", content="Report", raw_content="Original", created_at_ms=200
        )
        local = inbox.deliver(title=None, content="Local")

        ((cursor, synced),) = inbox.changes(after_revision=0, limit=1)
        ((_, next_card),) = inbox.changes(after_revision=cursor, limit=1)
        asyncio.run(inbox.publish_arrivals())

        assert synced == dataclasses.replace(card, raw_content=None)
        assert next_card == local
        assert published == [card, local]
        assert gateway.get(card.card_id) == card
