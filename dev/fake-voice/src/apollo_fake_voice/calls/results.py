from __future__ import annotations

import re

from apollo_fake_voice.calls import turns

_ORDER = re.compile(
    r"\b(?:tell|ask) (?:the user|them) "
    r"(?:(?:now|only)\b(?:[^:]*\bkey points:)?[^:]*:|now to\b)\s*",
    re.IGNORECASE,
)
_KEY_POINTS = re.compile(r"\bkey points:", re.IGNORECASE)
_WORDS_OF_KEY_POINTS = 30
_SILENCE = re.compile(r"\bstay silent\b", re.IGNORECASE)
_REMINDER = re.compile(r"\b(?:has|have) not\b", re.IGNORECASE)


def without_order(text: str) -> str:
    order = _ORDER.search(text)
    return text if order is None else text[order.end() :]


class ResultMemory:
    def __init__(self) -> None:
        self._unanswered: list[str] = []
        self._unsaid: dict[str, tuple[str, ...]] = {}

    def expect_answer(self, delegation_id: str) -> None:
        self._unanswered.append(delegation_id)

    def choose_words(self, delegation_id: str | None, text: str) -> tuple[str, ...]:
        order = _ORDER.search(text)
        if order is None:
            is_answer = self._answered_by(delegation_id) is not None
            return turns.split_pieces(text) if is_answer else ()
        if _SILENCE.search(order.group()):
            return ()
        fact = text[order.end() :]
        if _KEY_POINTS.search(order.group()):
            fact = " ".join(fact.split()[:_WORDS_OF_KEY_POINTS])
        words = turns.split_pieces(fact)
        if _REMINDER.search(text[: order.end()]):
            return self._unsaid.get(fact, words)
        return words

    def start_telling(self, delegation_id: str | None, text: str) -> None:
        self._unsaid[without_order(text)] = ()
        answered = self._answered_by(delegation_id)
        if answered is not None:
            self._unanswered.remove(answered)

    def cut_off(self, text: str, unsaid: tuple[str, ...]) -> None:
        self._unsaid[without_order(text)] = unsaid

    def _answered_by(self, delegation_id: str | None) -> str | None:
        if delegation_id is None:
            return self._unanswered[0] if self._unanswered else None
        return delegation_id if delegation_id in self._unanswered else None
