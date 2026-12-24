from __future__ import annotations

import re
import unicodedata

_WORD = re.compile(r"\d+|[^\W\d_]+")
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
_FULL_HOUR = "00"
_NOON = 12


def words_of(text: str) -> tuple[str, ...]:
    plain = unicodedata.normalize("NFKD", text.lower().translate(_APOSTROPHES))
    spelled = _WORD.findall(
        "".join(mark for mark in plain if not unicodedata.combining(mark))
    )
    words: list[str] = []
    number: int | None = None
    for word in spelled:
        value = _NUMBERS.get(word)
        if number is not None and word == "hundred":
            number *= 100
            words[-1] = str(number)
        elif number is not None and value is not None and _has_room_for(number, value):
            number += value
            words[-1] = str(number)
        elif word != _FULL_HOUR:
            number = value
            words.append(word if value is None else str(value))
    return tuple(words)


def says(words: tuple[str, ...], phrase: str) -> bool:
    wanted = words_of(phrase)
    return any(
        all(map(_matches, words[start:], wanted))
        for start in range(len(words) - len(wanted) + 1)
    )


def numbers_in(words: tuple[str, ...]) -> set[int]:
    return {int(word) for word in words if word.isdigit()}


def as_spoken(numbers: set[int]) -> set[int]:
    return numbers | {number - _NOON for number in numbers if number > _NOON}


def _has_room_for(number: int, value: int) -> bool:
    zeros = "0" * len(str(value))
    return number >= _SMALLEST_TO_GROW and str(number).endswith(zeros)


def _matches(word: str, wanted: str) -> bool:
    return word == wanted if wanted.isdigit() else word.startswith(wanted)
