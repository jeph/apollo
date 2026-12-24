from __future__ import annotations

import collections
import dataclasses
import math
from typing import TYPE_CHECKING, Literal

from apollo_fake_voice.calls import events, scripts, turns

if TYPE_CHECKING:
    from collections.abc import Iterator

TICK_MS = 200

_ANSWER_DELAY = 2
_HAND_OVER_DELAY = 2
_SAME_TURN_GAP = 4
_VOICE_TAIL = 5
_TURN_TAIL = 11
_TURN_OVERLAP_MS = 2 * TICK_MS
_CLOSING_TICKS = 2
_USAGE_INTERVAL = 15_000 // TICK_MS
_TALKED_OVER_AFTER_WORDS = 2

CLIENT_REQUEST = "client_request"


@dataclasses.dataclass(frozen=True)
class Hearing:
    has_audio: bool
    is_speaking: bool


@dataclasses.dataclass(frozen=True)
class Ending:
    how: Literal["closed", "dropped"]
    reason: str


@dataclasses.dataclass(frozen=True)
class _Interruption:
    after_words: int
    user_says: str
    stops_voice: bool


@dataclasses.dataclass
class _Utterance:
    pieces: tuple[str, ...]
    not_before: int
    over_user: bool = False
    is_result: bool = False
    interruption: _Interruption | None = None
    spoken: int = 0
    is_over: bool = False


@dataclasses.dataclass
class _Closing:
    reason: str
    ticks_left: int = _CLOSING_TICKS


def _interruption(reaction: scripts.Reaction, words: int) -> _Interruption | None:
    match reaction:
        case scripts.CutOff(after_words=after_words, user_says=user_says):
            before_the_end = max(1, min(after_words, words - 1))
            return _Interruption(before_the_end, user_says, stops_voice=True)
        case scripts.TalkOver(user_says=user_says):
            after = min(_TALKED_OVER_AFTER_WORDS, words)
            return _Interruption(after, user_says, stops_voice=False)
        case _:
            return None


class Conversation:
    def __init__(
        self,
        script: scripts.Script,
        ids: events.IdGenerator,
        started: events.SessionStarted,
    ) -> None:
        self._script = script
        self._ids = ids
        self._started = started
        self._reactions = collections.deque(script.results)
        self._inbox: collections.deque[events.Command] = collections.deque()
        self._turns = turns.TurnLog(ids)
        self._user = turns.Speech()
        self._voice = turns.Speech()
        self._utterances: collections.deque[_Utterance] = collections.deque()
        self._utterance: _Utterance | None = None
        self._handed_over: list[events.HandedOver] = []
        self._delegation_ids: set[str] = set()
        self._results_over = 0
        self._results_awaited = 0
        self._user_is_speaking = False
        self._has_unanswered_speech = False
        self._ticks = 0
        self._elapsed_ms = 0
        self._closing: _Closing | None = None
        self._progress = self._perform_script()
        self.ending: Ending | None = None

    @property
    def is_talking(self) -> bool:
        return self._voice.is_pending or self._voice.ticks_since_piece < _VOICE_TAIL

    def receive(self, command: events.Command) -> None:
        self._inbox.append(command)

    def tick(self, hearing: Hearing) -> tuple[events.Event, ...]:
        opening = () if self._ticks else (self._started,)
        self._ticks += 1
        if self._closing is not None:
            return (*opening, *self._advance_closing(self._closing))

        self._listen(hearing)
        span = events.Span(self._elapsed_ms, self._elapsed_ms + TICK_MS)
        timed = [*self._answer_command(span), *self._advance_talk(span)]
        if hearing.has_audio or timed or self._elapsed_ms:
            self._elapsed_ms = span.end_ms
        if self._ticks % _USAGE_INTERVAL == 0:
            timed.append(events.UsageUpdated(self._elapsed_ms))
        return (*opening, *timed)

    def _advance_closing(self, closing: _Closing) -> tuple[events.Event, ...]:
        self._elapsed_ms += TICK_MS
        closing.ticks_left -= 1
        if closing.ticks_left:
            return ()
        self.ending = Ending("closed", closing.reason)
        return (events.SessionClosed(closing.reason, self._elapsed_ms),)

    def _close(self, reason: str) -> None:
        self._voice.stop()
        self._closing = _Closing(reason)

    def _listen(self, hearing: Hearing) -> None:
        starts_speaking = hearing.is_speaking and not self._user_is_speaking
        self._user_is_speaking = hearing.is_speaking
        if not starts_speaking:
            return
        self._has_unanswered_speech = True
        if self._script.interruptible:
            self._stop_voice()

    def _answer_command(self, span: events.Span) -> list[events.Event]:
        if not self._inbox:
            return []
        match self._inbox.popleft():
            case events.Close():
                self._close(CLIENT_REQUEST)
                return []
            case events.Invalid() as invalid:
                return [self._reject(invalid)]
            case events.Append() as append:
                return [self._append(append, span)]

    def _reject(self, invalid: events.Invalid) -> events.CommandRejected:
        return events.CommandRejected(
            event_id=self._ids.next_id("event"),
            message=invalid.message,
            param=invalid.param,
            client_event_id=invalid.client_event_id,
        )

    def _append(self, append: events.Append, span: events.Span) -> events.Event:
        delegation_id = append.delegation_id
        if delegation_id is not None and delegation_id not in self._delegation_ids:
            return self._reject(
                events.Invalid(
                    message=f"Unknown delegation item: {delegation_id!r}.",
                    param="delegation_item_id",
                    client_event_id=append.client_event_id,
                )
            )
        if append.is_speakable:
            self._react_to_result(append.text)
        return events.Appended(delegation_id, span)

    def _react_to_result(self, text: str) -> None:
        reaction = self._reactions.popleft() if self._reactions else scripts.Speak()
        if isinstance(reaction, scripts.Ignore):
            self._results_over += 1
            return
        paraphrase = reaction.say if isinstance(reaction, scripts.Speak) else ""
        pieces = turns.split_pieces(paraphrase or text)
        self._utterances.append(
            _Utterance(
                pieces=pieces,
                not_before=self._ticks + _ANSWER_DELAY,
                is_result=True,
                interruption=_interruption(reaction, len(pieces)),
            )
        )

    def _advance_talk(self, span: events.Span) -> list[events.Event]:
        next(self._progress, None)
        if self._closing is not None or self.ending is not None:
            return []
        spoken: list[turns.Spoken] = []
        if (user_piece := self._user.advance()) is not None:
            spoken.append(turns.Spoken("user", user_piece))
        if (voice_piece := self._advance_voice()) is not None:
            spoken.append(turns.Spoken("assistant", voice_piece))
        finish = self._is_open_turn_over(span, spoken)
        handed_over, self._handed_over = self._handed_over, []
        return [*self._turns.advance(span, spoken, finish=finish), *handed_over]

    def _advance_voice(self) -> str | None:
        if self._utterance is None and self._utterances:
            self._start_utterance(self._utterances[0])
        piece = self._voice.advance()
        if piece is None or self._utterance is None:
            return piece
        self._utterance.spoken += 1
        self._interrupt(self._utterance)
        if not self._voice.is_pending:
            self._finish_utterance()
        return piece

    def _start_utterance(self, utterance: _Utterance) -> None:
        if not utterance.over_user and not self._has_floor(utterance):
            return
        self._utterances.popleft()
        self._utterance = utterance
        self._voice.add(utterance.pieces)

    def _has_floor(self, utterance: _Utterance) -> bool:
        voice_turn_is_ending = (
            self._turns.open_role == "assistant"
            and self._voice.ticks_since_piece >= _TURN_TAIL
        )
        return (
            self._ticks >= utterance.not_before
            and not self._user_is_speaking
            and not self._user.is_pending
            and self._user.ticks_since_piece >= _ANSWER_DELAY
            and self._voice.ticks_since_piece >= _SAME_TURN_GAP
            and not voice_turn_is_ending
        )

    def _interrupt(self, utterance: _Utterance) -> None:
        interruption = utterance.interruption
        if interruption is None or utterance.spoken != interruption.after_words:
            return
        self._user.add(turns.split_pieces(interruption.user_says))
        if interruption.stops_voice:
            self._stop_voice()

    def _stop_voice(self) -> None:
        if self._utterance is None:
            return
        self._voice.stop()
        self._finish_utterance()

    def _finish_utterance(self) -> None:
        if self._utterance is None:
            return
        self._utterance.is_over = True
        self._results_over += self._utterance.is_result
        self._utterance = None

    def _is_open_turn_over(
        self,
        span: events.Span,
        spoken: list[turns.Spoken],
    ) -> bool:
        role = self._turns.open_role
        if any(piece.role == role for piece in spoken):
            return False
        if role == "assistant":
            return (
                not self._voice.is_pending
                and self._voice.ticks_since_piece >= _TURN_TAIL
            )
        if self._user.is_pending:
            return False
        answered_since = self._turns.waiting_since_ms
        if answered_since is not None:
            return span.start_ms - answered_since >= _TURN_OVERLAP_MS
        return not self._user_is_speaking and self._user.ticks_since_piece >= _TURN_TAIL

    def _perform_script(self) -> Iterator[None]:
        while True:
            for step in self._script.steps:
                yield from self._perform(step)
            if not self._script.repeat:
                return
            yield

    def _perform(self, step: scripts.Step) -> Iterator[None]:
        match step:
            case (
                scripts.WaitForSpeech()
                | scripts.WaitForSilence()
                | scripts.WaitForResult()
                | scripts.Wait()
            ):
                yield from self._wait_for(step)
            case scripts.Transcribe(text=text, wait=wait):
                yield from self._transcribe(text, wait=wait)
            case scripts.HandOver():
                yield from self._hand_over(step)
            case scripts.Say():
                yield from self._say(step)
            case scripts.End(reason=reason):
                self._close(reason)
            case scripts.Drop():
                self.ending = Ending("dropped", "dropped")

    def _wait_for(
        self,
        step: scripts.WaitForSpeech
        | scripts.WaitForSilence
        | scripts.WaitForResult
        | scripts.Wait,
    ) -> Iterator[None]:
        match step:
            case scripts.WaitForSpeech():
                while not self._has_unanswered_speech:
                    yield
                self._has_unanswered_speech = False
            case scripts.WaitForSilence():
                while self._user_is_speaking:
                    yield
            case scripts.WaitForResult():
                yield from self._wait_for_result()
            case scripts.Wait(seconds=seconds):
                for _ in range(math.ceil(seconds * 1000 / TICK_MS)):
                    yield

    def _wait_for_result(self) -> Iterator[None]:
        self._results_awaited += 1
        while self._results_over < self._results_awaited:
            yield
        while self._voice_turn_is_open():
            yield

    def _transcribe(self, text: str, *, wait: bool) -> Iterator[None]:
        self._has_unanswered_speech = False
        self._user.add(turns.split_pieces(text))
        while wait and self._user.is_pending:
            yield

    def _hand_over(self, step: scripts.HandOver) -> Iterator[None]:
        while self._user.is_pending or self._turns.waiting_since_ms is not None:
            yield
        for _ in range(_HAND_OVER_DELAY):
            yield
        self._has_unanswered_speech = False
        turn = self._turns.last_user_turn
        for request in step.requests or (turn.transcript.strip(),):
            self._announce_hand_over(request, turn)
        if step.say:
            yield from self._say(scripts.Say(step.say))

    def _announce_hand_over(self, request: str, turn: turns.Turn) -> None:
        item_id = self._ids.next_id("item")
        self._delegation_ids.add(item_id)
        self._handed_over.append(
            events.HandedOver(
                item_id=item_id,
                handoff_number=len(self._delegation_ids),
                request=request,
                user_turn_id=turn.id,
                offset_ms=self._elapsed_ms,
            )
        )

    def _say(self, step: scripts.Say) -> Iterator[None]:
        utterance = _Utterance(
            pieces=turns.split_pieces(step.text),
            not_before=self._ticks + _ANSWER_DELAY,
            over_user=step.over_user,
        )
        if step.over_user:
            self._utterances.appendleft(utterance)
        else:
            self._utterances.append(utterance)
        while step.wait and (not utterance.is_over or self._voice_turn_is_open()):
            yield

    def _voice_turn_is_open(self) -> bool:
        return (
            self._turns.open_role == "assistant"
            or self._turns.waiting_since_ms is not None
        )
