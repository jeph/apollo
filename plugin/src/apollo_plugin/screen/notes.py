from __future__ import annotations

import collections
import threading
from typing import TYPE_CHECKING

from apollo_plugin.screen import tool_result

if TYPE_CHECKING:
    from collections.abc import Iterable

AVAILABLE = (
    "[Apollo: The user is now asking from the phone assistant, so "
    f"{tool_result.TOOL_NAME} is available. If seeing their screen would help, call it "
    "first, before other work, because they may switch apps or close the assistant at "
    "any time. It can still fail.]"
)
UNAVAILABLE = (
    f"[Apollo: The user has left the phone assistant, so {tool_result.TOOL_NAME} is "
    "not expected to work anymore.]"
)
_REMEMBERED_MESSAGES = 256


def next_note(newest_first: Iterable[str], *, can_show_screen: bool) -> str | None:
    was_available = _is_available(newest_first)
    if can_show_screen == was_available:
        return None
    return AVAILABLE if can_show_screen else UNAVAILABLE


def _is_available(newest_first: Iterable[str]) -> bool:
    for text in newest_first:
        available = text.rfind(AVAILABLE)
        unavailable = text.rfind(UNAVAILABLE)
        if available != unavailable:
            return available > unavailable
    return False


class ScreenOffers:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._offers: collections.OrderedDict[str, bool] = collections.OrderedDict()

    def remember(self, client_message_id: str, *, can_show_screen: bool) -> None:
        with self._lock:
            self._offers[client_message_id] = can_show_screen
            if len(self._offers) > _REMEMBERED_MESSAGES:
                self._offers.popitem(last=False)

    def can_show_screen(self, client_message_id: str) -> bool | None:
        with self._lock:
            return self._offers.get(client_message_id)
