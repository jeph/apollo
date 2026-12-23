from __future__ import annotations

import asyncio
import re

import sqlalchemy
import sqlalchemy.exc

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.chat import search

_MATCH_START = "\x02"
_MATCH_END = "\x03"
_ADJACENT_MATCHES = re.compile(f"{_MATCH_END}(\\s+){_MATCH_START}")
_MATCH = re.compile(f"{_MATCH_START}([^{_MATCH_END}]*){_MATCH_END}")
_SNIPPET_TOKENS = 24
_MAX_PART_LENGTH = 160

_SYNC_INDEX = (
    """
    CREATE VIRTUAL TABLE IF NOT EXISTS chat_search USING fts5(
        content,
        tokenize = 'unicode61 remove_diacritics 2',
        prefix = '1 2'
    )
    """,
    """
    CREATE TRIGGER IF NOT EXISTS chat_search_insert
    AFTER INSERT ON chat_messages BEGIN
        INSERT INTO chat_search (rowid, content) VALUES (
            new.message_id,
            json_extract(CAST(new.payload AS TEXT), '$.content')
        );
    END
    """,
    """
    CREATE TRIGGER IF NOT EXISTS chat_search_update
    AFTER UPDATE OF payload ON chat_messages BEGIN
        UPDATE chat_search
        SET content = json_extract(CAST(new.payload AS TEXT), '$.content')
        WHERE rowid = new.message_id;
    END
    """,
    """
    CREATE TRIGGER IF NOT EXISTS chat_search_delete
    AFTER DELETE ON chat_messages BEGIN
        DELETE FROM chat_search WHERE rowid = old.message_id;
    END
    """,
    """
    DELETE FROM chat_search
    WHERE rowid NOT IN (SELECT message_id FROM chat_messages)
    """,
    """
    INSERT INTO chat_search (rowid, content)
    SELECT message_id, json_extract(CAST(payload AS TEXT), '$.content')
    FROM chat_messages
    WHERE message_id NOT IN (SELECT rowid FROM chat_search)
    """,
)

_FIND_CONVERSATIONS = sqlalchemy.text(
    """
    WITH latest AS MATERIALIZED (
        SELECT message.conversation_id,
               max(message.message_id) AS message_id,
               count(*) AS match_count
        FROM chat_search
        JOIN chat_messages AS message ON message.message_id = chat_search.rowid
        WHERE chat_search MATCH :query
        GROUP BY message.conversation_id
        HAVING :before_id IS NULL OR max(message.message_id) < :before_id
        ORDER BY max(message.message_id) DESC
        LIMIT :limit
    )
    SELECT latest.conversation_id,
           latest.message_id,
           latest.match_count,
           json_extract(CAST(message.payload AS TEXT), '$.role') AS role,
           json_extract(CAST(message.payload AS TEXT), '$.timestamp_ms')
               AS timestamp_ms,
           snippet(chat_search, 0, :match_start, :match_end, '…', :tokens)
               AS snippet
    FROM latest
    JOIN chat_search ON chat_search.rowid = latest.message_id
    JOIN chat_messages AS message ON message.message_id = latest.message_id
    WHERE chat_search MATCH :query
    ORDER BY latest.message_id DESC
    """
)


class SqliteMessageIndex:
    def __init__(self, engine: sqlalchemy.Engine) -> None:
        self._engine = engine
        with engine.begin() as connection:
            for statement in _SYNC_INDEX:
                connection.exec_driver_sql(statement)

    async def find_conversations(
        self, terms: tuple[str, ...], *, before_id: int | None, limit: int
    ) -> tuple[search.ConversationMatch, ...]:
        return await asyncio.to_thread(
            self._find_conversations, terms, before_id, limit
        )

    def _find_conversations(
        self, terms: tuple[str, ...], before_id: int | None, limit: int
    ) -> tuple[search.ConversationMatch, ...]:
        parameters = {
            "query": " ".join(_prefix_phrase(term) for term in terms),
            "before_id": before_id,
            "limit": limit,
            "match_start": _MATCH_START,
            "match_end": _MATCH_END,
            "tokens": _SNIPPET_TOKENS,
        }
        try:
            with self._engine.connect() as connection:
                rows = connection.execute(_FIND_CONVERSATIONS, parameters).all()
        except sqlalchemy.exc.SQLAlchemyError as exc:
            msg = "Chat message search unavailable"
            raise chat_domain.GatewayUnavailableError(msg) from exc
        return tuple(
            search.ConversationMatch(
                conversation_id=row.conversation_id,
                message_id=row.message_id,
                role=chat_domain.MessageRole(row.role),
                timestamp_ms=row.timestamp_ms,
                match_count=row.match_count,
                snippet=_snippet_parts(row.snippet),
            )
            for row in rows
        )


def _prefix_phrase(term: str) -> str:
    escaped = term.replace('"', '""')
    return f'"{escaped}"*'


def _snippet_parts(marked: str) -> tuple[search.SnippetPart, ...]:
    pieces = _MATCH.split(_ADJACENT_MATCHES.sub(r"\1", marked))
    parts: list[search.SnippetPart] = []
    for index, text in enumerate(pieces):
        clipped = text[-_MAX_PART_LENGTH:] if index == 0 else text[:_MAX_PART_LENGTH]
        if clipped:
            parts.append(search.SnippetPart(clipped, matched=index % 2 == 1))
    return tuple(parts)
