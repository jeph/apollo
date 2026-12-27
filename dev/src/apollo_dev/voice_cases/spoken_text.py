from __future__ import annotations

import itertools
import re
import unicodedata
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Iterator

_SENTENCE_ENDS = frozenset(".!?")
_WORD = re.compile(r"\d+|[^\W\d_]+|[.!?]")
_APOSTROPHES = str.maketrans("", "", "'\N{RIGHT SINGLE QUOTATION MARK}")
_NUMBERS = {
    "zero": 0,
    "one": 1,
    "two": 2,
    "three": 3,
    "four": 4,
    "five": 5,
    "six": 6,
    "seven": 7,
    "eight": 8,
    "nine": 9,
    "ten": 10,
    "eleven": 11,
    "twelve": 12,
    "thirteen": 13,
    "fourteen": 14,
    "fifteen": 15,
    "sixteen": 16,
    "seventeen": 17,
    "eighteen": 18,
    "nineteen": 19,
    "twenty": 20,
    "thirty": 30,
    "forty": 40,
    "fifty": 50,
    "sixty": 60,
    "seventy": 70,
    "eighty": 80,
    "ninety": 90,
}
_SMALLEST_TO_GROW = 20
_HUNDRED = 100
_FULL_HOUR = "00"
_NOON = 12
_HOUR_MINUTES = 60
_AFTER_THE_HOUR = {"past", "after"}
_BEFORE_THE_HOUR = {"to", "till", "til", "before"}
_ROUND_MINUTES = {"5", "10", "20", "25"}


def words_of(text: str) -> tuple[str, ...]:
    return _with_clock_times(words_without_clock_times(text))


def words_without_clock_times(text: str) -> tuple[str, ...]:
    plain = unicodedata.normalize("NFKD", text.lower().translate(_APOSTROPHES))
    spelled = _WORD.findall(
        "".join(mark for mark in plain if not unicodedata.combining(mark))
    )
    words: list[str] = []
    number: int | None = None
    for word, following in itertools.zip_longest(spelled, spelled[1:], fillvalue=""):
        if word in _SENTENCE_ENDS:
            number = None
            continue
        value = _HUNDRED if word == "hundred" else _NUMBERS.get(word)
        is_between_numbers = (
            bool(words) and words[-1].isdigit() and _is_number(following)
        )
        if word == _FULL_HOUR or (word == "oh" and is_between_numbers):
            continue
        ends_in_hundred = number is not None and number % _HUNDRED == 0
        if word == "and" and ends_in_hundred and is_between_numbers:
            continue
        if number is not None and word == "hundred":
            number *= _HUNDRED
            words[-1] = str(number)
        elif number is not None and value is not None and _has_room_for(number, value):
            number += value
            words[-1] = str(number)
        else:
            number = value
            words.append(_written(word) if value is None else str(value))
    return tuple(words)


def says(words: tuple[str, ...], phrase: str) -> bool:
    return any(True for _ in places_of(words, phrase))


def places_of(words: tuple[str, ...], phrase: str) -> Iterator[int]:
    *start, end = words_of(phrase)
    size = len(start) + 1
    for at in range(len(words) - size + 1):
        *said, last = words[at : at + size]
        if said == start and _matches(last, end):
            yield at


def numbers_in(words: tuple[str, ...]) -> set[int]:
    return {int(word) for word in words if word.isdigit()}


def as_spoken(numbers: set[int]) -> set[int]:
    return numbers | {number - _NOON for number in numbers if number > _NOON}


def _with_clock_times(words: tuple[str, ...]) -> tuple[str, ...]:
    timed: list[str] = []
    rest = words
    while rest:
        time = None if timed and timed[-1].isdigit() else _clock_time(rest)
        if time is None:
            timed.append(rest[0])
            rest = rest[1:]
        else:
            hour, minute, length = time
            timed += [str(hour), str(minute)]
            rest = rest[length:]
    return tuple(timed)


def _clock_time(words: tuple[str, ...]) -> tuple[int, int, int] | None:
    match words:
        case ["half", "past", hour, *rest]:
            minute, direction, length = "30", "past", 3
        case ["quarter", direction, hour, *rest]:
            minute, length = "15", 3
        case [minute, "minute" | "minutes", direction, hour, *rest] if minute.isdigit():
            length = 4
        case [minute, direction, hour, *rest] if minute in _ROUND_MINUTES:
            length = 3
        case _:
            return None
    if not hour.isdigit() or not 1 <= int(hour) <= _NOON or _starts_with_number(rest):
        return None
    if direction in _AFTER_THE_HOUR:
        return int(hour), int(minute), length
    if direction in _BEFORE_THE_HOUR:
        return (int(hour) - 1) or _NOON, _HOUR_MINUTES - int(minute), length
    return None


def _starts_with_number(words: list[str]) -> bool:
    return bool(words) and words[0].isdigit()


def _is_number(word: str) -> bool:
    return word.isdigit() or word in _NUMBERS


def _written(word: str) -> str:
    return str(int(word)) if word.isdigit() else word


def _has_room_for(number: int, value: int) -> bool:
    zeros = "0" * len(str(value))
    return number >= _SMALLEST_TO_GROW and str(number).endswith(zeros)


def _matches(word: str, wanted: str) -> bool:
    return word == wanted if wanted.isdigit() else word.startswith(wanted)
