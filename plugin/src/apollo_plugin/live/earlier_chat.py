from __future__ import annotations

import dataclasses
import enum
import itertools
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from collections.abc import Iterable

# OpenAI takes 128 messages with 8,192 tokens at the start of a call, which its
# instructions share. A token has at least two bytes of normal text.
MAX_LINES = 100
MAX_BYTES = 10_000
_CUT_OFF = " […]"


class Writer(enum.StrEnum):
    USER = "user"
    ASSISTANT = "assistant"


@dataclasses.dataclass(frozen=True)
class Line:
    writer: Writer
    text: str = dataclasses.field(repr=False)


@dataclasses.dataclass(frozen=True)
class EarlierChat:
    lines: tuple[Line, ...] = ()
    is_complete: bool = True


NO_CHAT = EarlierChat()


class ChatReader(Protocol):
    async def read_latest(self, conversation_id: str) -> EarlierChat: ...


def newest(lines: Iterable[Line], *, is_complete: bool) -> EarlierChat:
    """Keep whole lines from the end until no more fit."""
    all_lines = tuple(line for line in lines if line.text.strip())
    if not all_lines:
        return EarlierChat(is_complete=is_complete)
    sizes = itertools.accumulate(
        len(line.text.encode()) for line in reversed(all_lines)
    )
    count = sum(size <= MAX_BYTES for size in itertools.islice(sizes, MAX_LINES))
    if count == 0:
        beginning = all_lines[-1].text.encode()[: MAX_BYTES - len(_CUT_OFF.encode())]
        text = f"{beginning.decode(errors='ignore')}{_CUT_OFF}"
        only = dataclasses.replace(all_lines[-1], text=text)
        return EarlierChat((only,), is_complete=is_complete and len(all_lines) == 1)
    return EarlierChat(
        all_lines[-count:], is_complete=is_complete and count == len(all_lines)
    )
