from __future__ import annotations

import asyncio
import logging

from apollo_plugin.inbox import domain

_LOGGER = logging.getLogger(__name__)
_POLL_SECONDS = 1.0


class InboxBridge:
    def __init__(self, inbox: domain.InboxService) -> None:
        self._inbox = inbox
        self._task: asyncio.Task[None] | None = None

    def start(self, loop: asyncio.AbstractEventLoop) -> None:
        if self._task is None:
            self._task = loop.create_task(self._watch())

    def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            self._task = None

    async def _watch(self) -> None:
        while True:
            try:
                await self._inbox.publish_arrivals()
            except domain.InboxUnavailableError:
                _LOGGER.warning("Cannot read the Inbox")
            await asyncio.sleep(_POLL_SECONDS)
