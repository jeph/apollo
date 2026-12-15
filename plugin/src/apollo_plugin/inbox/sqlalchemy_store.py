from __future__ import annotations

import contextlib
import operator
from typing import TYPE_CHECKING, cast

import sqlalchemy.exc
from sqlalchemy import orm as sa_orm

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.storage import sqlalchemy_db

if TYPE_CHECKING:
    from collections.abc import Generator, Sequence


class InboxCardRow(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "inbox_cards"
    __table_args__ = (
        sqlalchemy.Index(
            "inbox_unread", "card_id", sqlite_where=sqlalchemy.text("is_read IS 0")
        ),
        {"sqlite_autoincrement": True},
    )

    card_id: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]",
        sa_orm.mapped_column(sqlalchemy.Integer, primary_key=True),
    )
    title: sa_orm.Mapped[str | None]
    content: sa_orm.Mapped[str]
    raw_content: sa_orm.Mapped[str | None]
    created_at_ms: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]",
        sa_orm.mapped_column(sqlalchemy.BigInteger),
    )
    is_read: sa_orm.Mapped[bool]
    conversation_id: sa_orm.Mapped[str | None] = cast(
        "sa_orm.Mapped[str | None]",
        sa_orm.mapped_column(
            sqlalchemy.String(chat_domain.MAX_IDENTIFIER_LENGTH),
            unique=True,
        ),
    )


class _InboxCardRevision(sqlalchemy_db.ApolloSqlBase):
    __tablename__ = "inbox_card_revisions"
    __table_args__ = ({"sqlite_autoincrement": True},)

    revision: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]", sa_orm.mapped_column(primary_key=True)
    )
    card_id: sa_orm.Mapped[int] = cast(
        "sa_orm.Mapped[int]",
        sa_orm.mapped_column(sqlalchemy.ForeignKey(InboxCardRow.card_id), unique=True),
    )


def _record_changes(
    session: sa_orm.Session, cards: Sequence[inbox_domain.InboxCard]
) -> None:
    if cards:
        session.execute(
            sqlalchemy.insert(_InboxCardRevision).prefix_with("OR REPLACE"),
            [{"card_id": card.card_id} for card in cards],
        )


def _to_card(row: InboxCardRow) -> inbox_domain.InboxCard:
    return inbox_domain.InboxCard(
        card_id=row.card_id,
        title=row.title,
        content=row.content,
        raw_content=row.raw_content,
        created_at_ms=row.created_at_ms,
        is_read=row.is_read,
        conversation_id=row.conversation_id,
    )


class SqlAlchemyInboxStore:
    def __init__(self, engine: sqlalchemy.Engine) -> None:
        self._sessions = sa_orm.sessionmaker(engine)

    @contextlib.contextmanager
    def _transaction(self) -> Generator[sa_orm.Session, None, None]:
        try:
            with self._sessions.begin() as session:
                yield session
        except sqlalchemy.exc.OperationalError as error:
            raise inbox_domain.InboxUnavailableError from error

    def add(
        self,
        *,
        title: str | None,
        content: str,
        created_at_ms: int,
        raw_content: str | None = None,
    ) -> inbox_domain.InboxCard:
        row = InboxCardRow(
            title=title,
            content=content,
            raw_content=raw_content,
            created_at_ms=created_at_ms,
            is_read=False,
        )
        with self._transaction() as session:
            session.add(row)
            session.flush()
            card = _to_card(row)
            _record_changes(session, (card,))
            return card

    def get(self, card_id: int) -> inbox_domain.InboxCard | None:
        with self._transaction() as session:
            row = session.get(InboxCardRow, card_id)
            return None if row is None else _to_card(row)

    def get_by_conversation(
        self,
        conversation_id: str,
    ) -> inbox_domain.InboxCard | None:
        statement = sqlalchemy.select(InboxCardRow).where(
            InboxCardRow.conversation_id == conversation_id,
        )
        with self._transaction() as session:
            row = session.scalar(statement)
            return None if row is None else _to_card(row)

    def list_cards(
        self, *, after_id: int = 0, limit: int | None = None
    ) -> tuple[inbox_domain.InboxCard, ...]:
        statement = (
            sqlalchemy.select(InboxCardRow)
            .where(InboxCardRow.card_id > after_id)
            .order_by(InboxCardRow.card_id)
            .limit(limit)
        )
        with self._transaction() as session:
            return tuple(_to_card(row) for row in session.scalars(statement))

    def changes(
        self, *, after_revision: int, limit: int
    ) -> tuple[tuple[int, inbox_domain.InboxCard], ...]:
        statement = (
            sqlalchemy.select(_InboxCardRevision.revision, InboxCardRow)
            .join_from(_InboxCardRevision, InboxCardRow)
            .options(
                sa_orm.with_expression(InboxCardRow.raw_content, sqlalchemy.null())
            )
            .where(_InboxCardRevision.revision > after_revision)
            .order_by(_InboxCardRevision.revision)
            .limit(limit)
        )
        with self._transaction() as session:
            return tuple(
                (revision, _to_card(row))
                for revision, row in session.execute(statement)
            )

    def latest_id(self) -> int:
        statement = sqlalchemy.select(sqlalchemy.func.max(InboxCardRow.card_id))
        with self._transaction() as session:
            latest = session.scalar(statement)
            return 0 if latest is None else latest

    def read_through_id(self) -> int:
        first_unread = (
            sqlalchemy.select(sqlalchemy.func.min(InboxCardRow.card_id))
            .where(InboxCardRow.is_read.is_(False))
            .scalar_subquery()
        )
        latest = sqlalchemy.select(sqlalchemy.func.max(InboxCardRow.card_id))
        statement = latest.where(
            InboxCardRow.card_id
            <= sqlalchemy.func.coalesce(first_unread - 1, latest.scalar_subquery())
        )
        with self._transaction() as session:
            through_id = session.scalar(statement)
            return 0 if through_id is None else through_id

    def mark_read(self, through_id: int) -> tuple[inbox_domain.InboxCard, ...]:
        statement = (
            sqlalchemy.update(InboxCardRow)
            .where(InboxCardRow.card_id <= through_id, InboxCardRow.is_read.is_(False))
            .values(is_read=True)
            .returning(InboxCardRow)
        )
        with self._transaction() as session:
            cards = [_to_card(row) for row in session.scalars(statement)]
            cards.sort(key=operator.attrgetter("card_id"))
            _record_changes(session, cards)
            return tuple(cards)

    def mark_replied(
        self,
        card_id: int,
        conversation_id: str,
    ) -> inbox_domain.InboxCard:
        statement = (
            sqlalchemy.update(InboxCardRow)
            .where(
                InboxCardRow.card_id == card_id,
                InboxCardRow.conversation_id.is_(None),
            )
            .values(is_read=True, conversation_id=conversation_id)
            .returning(InboxCardRow)
        )
        with self._transaction() as session:
            card = _to_card(session.scalars(statement).one())
            _record_changes(session, (card,))
            return card

    def unlink_conversation(
        self,
        conversation_id: str,
    ) -> inbox_domain.InboxCard | None:
        statement = (
            sqlalchemy.update(InboxCardRow)
            .where(InboxCardRow.conversation_id == conversation_id)
            .values(conversation_id=None)
            .returning(InboxCardRow)
        )
        with self._transaction() as session:
            row = session.scalars(statement).one_or_none()
            if row is None:
                return None
            card = _to_card(row)
            _record_changes(session, (card,))
            return card
