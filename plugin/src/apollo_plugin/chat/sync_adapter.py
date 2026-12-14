from __future__ import annotations

import asyncio
import dataclasses
import itertools
from typing import TYPE_CHECKING

from apollo_plugin.chat import domain as chat_domain
from apollo_plugin.inbox import domain as inbox_domain
from apollo_plugin.inbox import rpc_adapter as inbox_rpc
from apollo_plugin.prompts import rpc_adapter as prompt_rpc
from apollo_plugin.rpc import domain as rpc
from apollo_plugin.rpc import wire_models

if TYPE_CHECKING:
    from collections.abc import Callable, Iterator, Sequence

    from apollo_plugin.chat import conversations
    from apollo_plugin.prompts import domain as prompts_domain

_MAX_DELETIONS = 4096
_PAGE_SIZE = 128
_INBOX_BATCH = 16


class ConversationIndex:
    def __init__(self, epoch: str) -> None:
        self._epoch = epoch
        self._revision = 0
        self._floor = 0
        self._current: dict[str, conversations.ConversationSummary] = {}
        self._versions: dict[str, int] = {}
        self._deleted: dict[str, int] = {}
        self._dirty: set[str] = set()
        self._lock = asyncio.Lock()

    def invalidate(self, conversation_id: str) -> None:
        self._dirty.add(conversation_id)

    def _since(self, cursor: str | None) -> int | None:
        epoch, _, suffix = (cursor or "").partition(":")
        if epoch != self._epoch or not suffix.isdecimal():
            return None
        revision = int(suffix)
        return revision if self._floor <= revision <= self._revision else None

    async def changes(
        self, service: conversations.ConversationService, cursor: str | None
    ) -> tuple[
        str, bool, tuple[conversations.ConversationSummary, ...], tuple[str, ...]
    ]:
        async with self._lock:
            dirty = self._dirty
            self._dirty = set()
            try:
                summaries = await service.sync_conversations()
            except (asyncio.CancelledError, chat_domain.GatewayUnavailableError):
                self._dirty.update(dirty)
                raise
            current = {item.conversation_id: item for item in summaries}
            removed = (self._current.keys() | dirty) - current.keys()
            changed = {
                key
                for key, item in current.items()
                if key in dirty or self._current.get(key) != item
            }
            if removed or changed:
                self._revision += 1
            for key in removed:
                self._versions.pop(key, None)
                self._deleted[key] = self._revision
            for key in changed:
                self._deleted.pop(key, None)
                self._versions[key] = self._revision
            self._current = current
            if len(self._deleted) > _MAX_DELETIONS:
                self._floor = self._revision
                self._deleted.clear()
            since = self._since(cursor)
            token = f"{self._epoch}:{self._revision}"
            if since is None:
                return token, True, summaries, ()
            return (
                token,
                False,
                tuple(
                    item for key, item in current.items() if self._versions[key] > since
                ),
                tuple(key for key, rev in self._deleted.items() if rev > since),
            )


def _summary(item: conversations.ConversationSummary) -> rpc.ConversationSummary:
    return rpc.ConversationSummary(
        conversation_id=item.conversation_id,
        title=item.title,
        emoji=item.emoji,
        title_source=rpc.ConversationTitleSource(item.title_source.value)
        if item.title_source is not None
        else None,
        latest_message_id=item.latest_message_id,
        latest_message_preview=item.latest_message_preview,
        last_read_message_id=item.last_read_message_id,
        created_at_ms=item.created_at_ms,
        updated_at_ms=item.updated_at_ms,
    )


class SyncSession:
    def __init__(
        self,
        *,
        index: ConversationIndex,
        service: conversations.ConversationService,
        inbox: inbox_domain.InboxService | None = None,
        prompts: Callable[[], Sequence[prompts_domain.ActivePrompt]] | None = None,
    ) -> None:
        self._index = index
        self._service = service
        self._inbox = inbox
        self._prompts = prompts
        self._pages: Iterator[rpc.SyncResponse] | None = None
        self._sequence = 0

    async def handle_sync(self, request: rpc.SyncRequest) -> rpc.SyncResponse:
        if request.continuation is None:
            self._pages = None
            try:
                self._pages = await self._start(request)
            except chat_domain.GatewayUnavailableError as exc:
                raise rpc.GatewayUnavailableError(exc.details) from exc
        elif self._pages is None or request.continuation != self._sequence:
            msg = "Expired sync continuation"
            raise rpc.InvalidParamsError(msg)
        pages = self._pages
        self._pages = None
        try:
            page = next(pages)
        except inbox_domain.InboxUnavailableError as exc:
            msg = "Inbox storage unavailable"
            raise rpc.GatewayUnavailableError(msg) from exc
        if page.continuation is None:
            return page
        self._sequence += 1
        self._pages = pages
        return dataclasses.replace(page, continuation=self._sequence)

    async def _start(self, request: rpc.SyncRequest) -> Iterator[rpc.SyncResponse]:
        cursor, reset, summaries, deleted = await self._index.changes(
            self._service, request.conversation_cursor
        )
        known = set(request.known_prompt_ids)
        active = self._prompts() if self._prompts else ()
        closed = known.difference(item.prompt_id for item in active)
        prompts = tuple(
            prompt_rpc.active_prompt_to_rpc(item)
            for item in active
            if item.prompt_id not in known
        )
        base = rpc.SyncResponse(
            conversation_cursor=cursor,
            reset_conversations=reset,
            inbox_revision=request.inbox_revision,
        )
        return self._paginate(base, summaries, deleted, prompts, tuple(closed))

    def _paginate(
        self,
        base: rpc.SyncResponse,
        summaries: Sequence[conversations.ConversationSummary],
        deleted: tuple[str, ...],
        prompts: tuple[rpc.PendingPrompt, ...],
        closed: tuple[str, ...],
    ) -> Iterator[rpc.SyncResponse]:
        for offset in itertools.count(0, _PAGE_SIZE):
            end = offset + _PAGE_SIZE
            cards = (
                self._inbox.changes(
                    after_revision=base.inbox_revision, limit=_INBOX_BATCH
                )
                if self._inbox
                else ()
            )
            more = len(cards) == _INBOX_BATCH or end < max(
                len(summaries), len(deleted), len(prompts), len(closed)
            )
            page = dataclasses.replace(
                base,
                conversations=tuple(_summary(item) for item in summaries[offset:end]),
                deleted_conversation_ids=deleted[offset:end],
                prompts=prompts[offset:end],
                closed_prompt_ids=closed[offset:end],
                continuation=1 if more else None,
            )
            yield from _fit(page, cards)
            if not more:
                return
            if cards:
                base = dataclasses.replace(base, inbox_revision=cards[-1][0])


def _fit(
    page: rpc.SyncResponse, cards: tuple[tuple[int, inbox_domain.InboxCard], ...]
) -> Iterator[rpc.SyncResponse]:
    result = dataclasses.replace(
        page,
        inbox=tuple(inbox_rpc.to_rpc(card) for _, card in cards),
        inbox_revision=cards[-1][0] if cards else page.inbox_revision,
    )
    if wire_models.fits_page(wire_models.sync_result_from_domain(result)):
        yield result
        return
    empty = rpc.SyncResponse(
        page.conversation_cursor,
        page.inbox_revision,
        page.reset_conversations,
        continuation=page.continuation,
    )
    if cards and page != empty:
        yield from _fit(dataclasses.replace(page, continuation=1), ())
        yield from _fit(empty, cards)
    elif len(cards) > 1:
        mid = len(cards) // 2
        yield from _fit(dataclasses.replace(page, continuation=1), cards[:mid])
        yield from _fit(
            dataclasses.replace(page, inbox_revision=cards[mid - 1][0]), cards[mid:]
        )
    elif cards and cards[0][1].content:
        revision, card = cards[0]
        step = wire_models.PAGE_BUDGET // 12
        for start in range(0, len(card.content), step):
            yield dataclasses.replace(
                page, continuation=1, inbox_prefix=card.content[start : start + step]
            )
        yield from _fit(page, ((revision, dataclasses.replace(card, content="")),))
    elif len(page.prompts) > 1:
        mid = len(page.prompts) // 2
        yield from _fit(
            dataclasses.replace(page, prompts=page.prompts[:mid], continuation=1), ()
        )
        yield from _fit(dataclasses.replace(empty, prompts=page.prompts[mid:]), ())
    else:
        msg = "Sync record exceeds the transport limit"
        raise rpc.GatewayUnavailableError(msg)
