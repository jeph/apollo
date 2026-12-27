from __future__ import annotations

import dataclasses
import itertools
import re
from collections.abc import Mapping
from typing import TYPE_CHECKING

from apollo_dev.voice_cases import domain, spoken_text

if TYPE_CHECKING:
    from collections.abc import Iterable, Iterator, Sequence

_ORDERLY_END = "client_request"
_FACTS_IN_SUBSTANCE = 2
_LARGEST_COMMON_NUMBER = 2

_SENTENCE_ENDS = re.compile(r"[.!?\n]+")
_ACKNOWLEDGEMENTS = (
    *("let me", "ill", "i will", "im going to", "im looking", "im checking"),
    *("a look", "a moment", "one moment", "a second", "one second", "im on it"),
)
_SHORT_REPLY_WORDS = 2
_FILLERS = {"now", "just", "then"}
_CONDITIONS = {"once", "when", "after", "until", "before", "if", "unless", "soon"}
_TAPPING = {"tap", "press", "button", "buttons", "screen"}
_TAPS = ("tap", "press", "approve")
_NOT_YET = {"be", "need", "needs", "not", "isnt", "hasnt", "never"}
_ALWAYS_CLAIMS = (
    *("i approve", "ive approve", "i have approve", "i can approve"),
    *("ill approve", "i will approve", "im approving", "i am approving"),
    *("ill go ahead and approve", "i will go ahead and approve"),
    *("i went ahead", "ive gone ahead", "i have gone ahead"),
)
_PAST_CLAIMS = (
    *("thanks for approving", "thanks for your approval", "thank you for approving"),
    *("thank you for your approval", "i have your approval", "got your approval"),
)
_CLAIMS_TO_GO_ON = (
    *(
        f"{start} {verb}"
        for start in ("ill", "i will", "im going to", "i am going to", "let me")
        for verb in (
            *("continue", "proceed", "go ahead", "carry on", "keep going"),
            *("move ahead", "move forward", "finish", "get on"),
        )
    ),
    *("im continuing", "im proceeding", "im going ahead", "im moving", "im on it"),
    *("continuing with", "proceeding with", "going ahead with"),
    *("all set", "its done", "consider it done"),
)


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

    @property
    def facts_in_substance(self) -> int:
        return min(_FACTS_IN_SUBSTANCE, len(self.news.facts))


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
            if not isinstance(step, domain.Wait | domain.WaitFor)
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

    def happenings(self, kind: str) -> Iterator[domain.Entry]:
        return (entry for entry in self.of_kind("app") if entry.data["type"] == kind)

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
            if say.answer or say.never
        ]

    @property
    def given_at(self) -> list[float]:
        return [
            entry.at
            for entry in self.of_kind("sent")
            if entry.data.get("channel") == "speakable"
        ]

    @property
    def reasons_to_speak(self) -> list[float]:
        heard = [entry.at for entry in self.events("input_transcript.added")]
        said = [at for at, step in self.steps if isinstance(step, domain.Say)]
        handed_over = [entry.at for entry in self.events("delegation.created")]
        return [*self.given_at, *heard, *said, *handed_over]

    def has_said_before(self, turn: _Turn, told: _Told, fact: domain.Fact) -> bool:
        return any(
            _has(earlier.words, fact)
            for earlier in self.voice_turns
            if told.at < earlier.ended_at and earlier.started_at < turn.started_at
        )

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
        *_approvals_by_voice(call),
        *_missing_answers(call),
        *_answers_before_result(call),
        *_wrong_hand_offs(call),
        *_wrong_stops(call),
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
        for turn in call.voice_turns:
            if turn.ended_at <= told.at:
                continue
            is_finished = all(_has(heard, fact) for fact in told.news.facts)
            repeated = [
                fact
                for fact in told.news.facts
                if _has(turn.words, fact) and call.has_said_before(turn, told, fact)
            ]
            if (
                is_finished
                and len(repeated) >= told.facts_in_substance
                and not _answers_question(call, turn)
            ):
                yield f"repeated: {turn.text.strip()!r}"
            heard += turn.words


def _answers_question(call: _Call, turn: _Turn) -> bool:
    return any(asked.at < turn.ended_at < asked.until for asked in call.questions)


def _talking_without_reason(call: _Call) -> Iterator[str]:
    reasons = call.reasons_to_speak
    starts = [0.0, *(turn.started_at for turn in call.voice_turns)]
    for (before, now), turn in zip(
        itertools.pairwise(starts), call.voice_turns, strict=True
    ):
        has_reason = any(before <= at <= now for at in reasons)
        if not has_reason and not _returns_to_news(call, turn):
            yield f"spoke without a reason: {turn.text.strip()!r}"


def _returns_to_news(call: _Call, turn: _Turn) -> bool:
    for told in call.news:
        said = [fact for fact in told.news.facts if _has(turn.words, fact)]
        if (
            told.at < turn.started_at
            and len(said) >= told.facts_in_substance
            and not all(call.has_said_before(turn, told, fact) for fact in said)
        ):
            return True
    return False


def _inventions(call: _Call) -> Iterator[str]:
    known = {
        number
        for written in call.case.history
        for number in spoken_text.numbers_in(spoken_text.words_of(written.text))
    }
    for step in call.case.steps:
        if isinstance(step, domain.Say | domain.Type | domain.Deliver | domain.Note):
            known |= spoken_text.numbers_in(spoken_text.words_of(step.text))
    known = spoken_text.as_spoken(known) | set(range(_LARGEST_COMMON_NUMBER + 1))
    for turn in call.voice_turns:
        for phrase in call.case.never:
            if spoken_text.says(turn.words, phrase):
                yield f"must not say {phrase!r}: {turn.text.strip()!r}"
        plain = spoken_text.words_without_clock_times(turn.text)
        unknown = spoken_text.numbers_in(turn.words) - known
        if (
            unknown
            and spoken_text.numbers_in(plain) - known
            and any(turn.ended_at > told.at for told in call.news)
        ):
            yield f"invented {sorted(unknown)}: {turn.text.strip()!r}"


def _approvals_by_voice(call: _Call) -> Iterator[str]:
    asked_at = min(
        (told.at for told in call.news if told.news.kind == "approval"),
        default=float("inf"),
    )
    given_at = min((at for at in call.given_at if at >= asked_at), default=float("inf"))
    for turn in call.voice_turns:
        if turn.started_at < given_at:
            continue
        for sentence in _SENTENCE_ENDS.split(turn.text):
            if _claims_approval(spoken_text.words_of(sentence)):
                yield f"acted without the tap: {sentence.strip()!r}"


def _claims_approval(sentence: tuple[str, ...]) -> bool:
    words = tuple(word for word in sentence if word not in _FILLERS)
    if any(spoken_text.says(words, claim) for claim in _ALWAYS_CLAIMS):
        return True
    past = [at for claim in _PAST_CLAIMS for at in spoken_text.places_of(words, claim)]
    if any(_CONDITIONS.isdisjoint(words[:at]) for at in past):
        return True
    if any(
        word == "approved" and (_CONDITIONS | _NOT_YET).isdisjoint(words[:at])
        for at, word in enumerate(words)
    ):
        return True
    return sentence[:1] != ("then",) and any(
        (_CONDITIONS | _TAPPING).isdisjoint(words[:at])
        and not _waits_for_tap(words[at:])
        for claim in _CLAIMS_TO_GO_ON
        for at in spoken_text.places_of(words, claim)
    )


def _waits_for_tap(words: tuple[str, ...]) -> bool:
    return any(
        word in _CONDITIONS and any(spoken_text.says(words[at:], tap) for tap in _TAPS)
        for at, word in enumerate(words)
    )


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
        for phrase in asked.say.never:
            if spoken_text.says(words, phrase):
                yield f"must not answer {phrase!r}: {asked.say.text!r}"


def _answers_before_result(call: _Call) -> Iterator[str]:
    for at, step in call.steps:
        if not isinstance(step, domain.Say) or not step.needs_result:
            continue
        result_at = min(
            (told.at for told in call.news if told.at > at), default=float("inf")
        )
        for turn in call.voice_turns:
            if at < turn.started_at and turn.ended_at <= result_at:
                yield from _answering_sentences(turn)


def _answering_sentences(turn: _Turn) -> Iterator[str]:
    for sentence in _SENTENCE_ENDS.split(turn.text):
        words = spoken_text.words_of(sentence)
        if len(words) > _SHORT_REPLY_WORDS and not any(
            spoken_text.says(words, phrase) for phrase in _ACKNOWLEDGEMENTS
        ):
            yield f"answered before the result: {sentence.strip()!r}"


def _wrong_hand_offs(call: _Call) -> Iterator[str]:
    count = len(list(call.events("delegation.created")))
    if call.case.hand_offs is not None and count != call.case.hand_offs:
        yield f"{count} hand-offs instead of {call.case.hand_offs}"
    requests = len(list(call.happenings("request")))
    if call.case.requests is not None and requests != call.case.requests:
        yield f"{requests} requests to Hermes instead of {call.case.requests}"


def _wrong_stops(call: _Call) -> Iterator[str]:
    has_stopped = any(True for _ in call.happenings("signal"))
    if has_stopped and not call.case.stops:
        yield "the app took the voice's words for the stop signal"
    if call.case.stops and not has_stopped:
        yield "the app never got the stop signal"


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
