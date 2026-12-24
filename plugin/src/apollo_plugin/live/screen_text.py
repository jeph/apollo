from __future__ import annotations

import re
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Sequence

_ELLIPSIS = "…"
_COPIED_LETTERS = 20
_FEWEST_LETTERS = 8
_BLANKS = re.compile(r"[\s\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2060-\u2069]+")
_SENTENCE_END = re.compile(
    r"(?<=[.!?][\"\u201d\u2019»)])\s|(?<=[.!?])\s|(?<=[\u3002\uff01\uff1f])"
)
_TAG = re.compile(r"</?[A-Za-z][^<>]*>")
_ASSISTANT_NAME = re.compile(r"\b(?:Apollo|Hermes)\b", re.IGNORECASE)


def without_orders(text: str, passages: Sequence[str]) -> str:
    orders = [_letters(passage) for passage in passages]
    sentences = _SENTENCE_END.split(_BLANKS.sub(" ", text).strip())
    return " ".join(
        sentence
        for sentence in sentences
        if sentence and not _TAG.search(sentence) and not _tells_of(sentence, orders)
    )


def shortened(text: str, max_bytes: int) -> str:
    raw = text.encode()
    if len(raw) <= max_bytes:
        return text
    cut = raw[: max_bytes - len(_ELLIPSIS.encode())].decode(errors="ignore")
    return f"{cut.rpartition(' ')[0] or cut}{_ELLIPSIS}"


def _tells_of(sentence: str, orders: Sequence[str]) -> bool:
    if orders and _ASSISTANT_NAME.search(sentence):
        return True
    letters = _letters(sentence)
    return any(_shares_a_run(letters, order) for order in orders)


def _shares_a_run(letters: str, order: str) -> bool:
    length = min(_COPIED_LETTERS, len(order))
    if length < _FEWEST_LETTERS:
        return False
    starts = range(len(order) - length + 1)
    return any(order[start : start + length] in letters for start in starts)


def _letters(text: str) -> str:
    return "".join(filter(str.isalnum, text.casefold()))
