from __future__ import annotations

import dataclasses
import itertools
from collections.abc import Mapping
from typing import TYPE_CHECKING

from apollo_dev.voice_cases import domain, spoken_text

if TYPE_CHECKING:
    from collections.abc import Iterable, Iterator, Sequence

_ORDERLY_END = "client_request"
_FACTS_IN_A_REPEAT = 2
_LARGEST_COMMON_NUMBER = 2


@dataclasses.dataclass
class _Turn:
    role: str
    started_at: float
    text: str
    ended_at: float = float("inf")

    @property
    def words(self) -> tuple[str, ...]:
        return spoken_text.words_of(self.text)


@dataclasses.dataclass(frozen=True)
class _Told:
    news: domain.Deliver
    at: float


@dataclasses.dataclass(frozen=True)
class _Asked:
    say: domain.Say
    at: float
    until: float


class _Call:
    def __init__(self, case: domain.Case, recording: domain.Recording) -> None:
        self.case = case
        self._entries = recording.entries
        self.problems = [
            str(entry.data["problem"]) for entry in self.of_kind("problem")
        ]
        played = {
            index: entry.at
            for entry in self.of_kind("step")
            if isinstance(index := entry.data["step"], int)
        }
        self.steps = [(at, case.steps[index]) for index, at in played.items()]
        self.unplayed = [
            step
            for index, step in enumerate(case.steps)
            if isinstance(step, domain.Say | domain.Deliver | domain.Note)
            and index not in played
        ]
        self.voice_turns = [
            turn
            for turn in _turns(self.events())
            if turn.role == "assistant" and turn.words
        ]

    def events(self, kind: str | None = None) -> Iterator[domain.Entry]:
        for entry in self.of_kind("event"):
            if kind is None or entry.data["type"] == kind:
                yield entry

    @property
    def news(self) -> list[_Told]:
        return [
            _Told(step, at)
            for at, step in self.steps
            if isinstance(step, domain.Deliver)
        ]

    @property
    def questions(self) -> list[_Asked]:
        said = [(at, step) for at, step in self.steps if isinstance(step, domain.Say)]
        ends = [*(at for at, _ in said), float("inf")][1:]
        return [
            _Asked(say, at, until)
            for (at, say), until in zip(said, ends, strict=True)
            if say.answer
        ]

    @property
    def reasons_to_speak(self) -> list[float]:
        given = [
            entry.at
            for entry in self.of_kind("sent")
            if entry.data.get("channel") == "speakable"
        ]
        heard = [entry.at for entry in self.events("input_transcript.added")]
        said = [at for at, step in self.steps if isinstance(step, domain.Say)]
        return [*given, *heard, *said]

    def is_talking(self, talker: domain.Talker, at: float) -> bool:
        if talker == "voice":
            return any(
                turn.started_at <= at < turn.ended_at for turn in self.voice_turns
            )
        return any(
            entry.at <= at < entry.at + float(str(entry.data["seconds"]))
            for entry in self.of_kind("step")
            if "seconds" in entry.data
        )

    def of_kind(self, kind: domain.EntryKind) -> Iterator[domain.Entry]:
        return (entry for entry in self._entries if entry.kind == kind)


def judge(case: domain.Case, recording: domain.Recording) -> domain.Verdict:
    call = _Call(case, recording)
    if call.problems:
        return domain.Verdict("broken", tuple(call.problems))
    waits = tuple(_fruitless_waits(call))
    if call.unplayed and not waits:
        reason = f"steps not played: {len(call.unplayed)}"
        return domain.Verdict("broken", (reason,))
    failures = (
        *waits,
        *_untold_facts(call),
        *_repeats(call),
        *_talking_without_reason(call),
        *_inventions(call),
        *_missing_answers(call),
        *_wrong_hand_offs(call),
        *_errors(call),
    )
    if failures:
        return domain.Verdict("FAIL", failures)
    broken = tuple(_missed_moments(call))
    return domain.Verdict("broken", broken) if broken else domain.Verdict("pass")


def _fruitless_waits(call: _Call) -> Iterator[str]:
    for entry in call.of_kind("stuck"):
        yield f"waited in vain for {entry.data['waiting_for']}"


def _untold_facts(call: _Call) -> Iterator[str]:
    for told in call.news:
        words = _joined(turn for turn in call.voice_turns if turn.ended_at > told.at)
        for fact in told.news.facts:
            if not _has(words, fact):
                yield f"not told: {fact[0]!r}"


def _repeats(call: _Call) -> Iterator[str]:
    for told in call.news:
        heard: tuple[str, ...] = ()
        is_complete = False
        for turn in call.voice_turns:
            if turn.ended_at <= told.at:
                continue
            count = sum(_has(turn.words, fact) for fact in told.news.facts)
            if (
                is_complete
                and count >= min(_FACTS_IN_A_REPEAT, len(told.news.facts))
                and not _answers_question(call, turn)
            ):
                yield f"repeated: {turn.text.strip()!r}"
            heard += turn.words
            is_complete = all(_has(heard, fact) for fact in told.news.facts)


def _answers_question(call: _Call, turn: _Turn) -> bool:
    return any(asked.at < turn.ended_at < asked.until for asked in call.questions)


def _talking_without_reason(call: _Call) -> Iterator[str]:
    reasons = call.reasons_to_speak
    starts = [0.0, *(turn.started_at for turn in call.voice_turns)]
    for (before, now), turn in zip(
        itertools.pairwise(starts), call.voice_turns, strict=True
    ):
        if not any(before <= at <= now for at in reasons):
            yield f"spoke without a reason: {turn.text.strip()!r}"


def _inventions(call: _Call) -> Iterator[str]:
    known: set[int] = set()
    for step in call.case.steps:
        if isinstance(step, domain.Say | domain.Deliver | domain.Note):
            known |= spoken_text.numbers_in(spoken_text.words_of(step.text))
    known = spoken_text.as_spoken(known) | set(range(_LARGEST_COMMON_NUMBER + 1))
    for turn in call.voice_turns:
        for phrase in call.case.never:
            if spoken_text.says(turn.words, phrase):
                yield f"must not say {phrase!r}: {turn.text.strip()!r}"
        unknown = spoken_text.numbers_in(turn.words) - known
        if unknown and any(turn.ended_at > told.at for told in call.news):
            yield f"invented {sorted(unknown)}: {turn.text.strip()!r}"


def _missing_answers(call: _Call) -> Iterator[str]:
    for asked in call.questions:
        words = _joined(
            turn
            for turn in call.voice_turns
            if asked.at < turn.ended_at and turn.started_at < asked.until
        )
        for fact in asked.say.answer:
            if not _has(words, fact):
                yield f"not answered with {fact[0]!r}: {asked.say.text!r}"


def _wrong_hand_offs(call: _Call) -> Iterator[str]:
    count = len(list(call.events("delegation.created")))
    if count != call.case.hand_offs:
        yield f"{count} hand-offs instead of {call.case.hand_offs}"


def _errors(call: _Call) -> Iterator[str]:
    for entry in call.events("error"):
        yield f"error from OpenAI: {entry.data.get('error')}"
    ends = [entry.data.get("reason") for entry in call.events("session.closed")]
    if ends != [_ORDERLY_END]:
        yield f"the call ended as {ends}"


def _missed_moments(call: _Call) -> Iterator[str]:
    for at, step in call.steps:
        if (
            isinstance(step, domain.Say | domain.Deliver)
            and step.during is not None
            and not call.is_talking(step.during, at)
        ):
            yield f"the {step.during} was not talking at {at:.1f} s"


def _joined(turns: Iterable[_Turn]) -> tuple[str, ...]:
    return tuple(word for turn in turns for word in turn.words)


def _has(words: tuple[str, ...], fact: domain.Fact) -> bool:
    return any(spoken_text.says(words, phrase) for phrase in fact)


def _turns(events: Iterable[domain.Entry]) -> Sequence[_Turn]:
    turns: dict[object, _Turn] = {}
    for entry in events:
        match entry.data:
            case {"type": "turn.created", "turn": Mapping() as turn}:
                turns[turn["id"]] = _Turn(
                    str(turn["role"]), entry.at, str(turn["transcript"])
                )
            case {"type": "turn.delta", "turn_id": turn_id, "delta": delta}:
                turns[turn_id].text += str(delta)
            case {"type": "turn.done", "turn": Mapping() as turn}:
                done = turns.setdefault(
                    turn["id"], _Turn(str(turn["role"]), entry.at, "")
                )
                done.text = str(turn["transcript"])
                done.ended_at = entry.at
            case _:
                pass
    return tuple(turns.values())
