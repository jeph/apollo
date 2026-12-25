from __future__ import annotations

import dataclasses

DEFAULT_HEARD = "Please find me a table for two tonight, around eight."
DEFAULT_ACKNOWLEDGEMENT = "I'm on it."
DEFAULT_CUT_AFTER_WORDS = 3
DEFAULT_END_REASON = "expired"
DEFAULT_INTERRUPTION = "Wait, hold on a second."


@dataclasses.dataclass(frozen=True)
class WaitForSpeech:
    pass


@dataclasses.dataclass(frozen=True)
class WaitForSilence:
    pass


@dataclasses.dataclass(frozen=True)
class WaitForResult:
    pass


@dataclasses.dataclass(frozen=True)
class WaitForCue:
    pass


@dataclasses.dataclass(frozen=True)
class Wait:
    seconds: float


@dataclasses.dataclass(frozen=True)
class Transcribe:
    text: str
    wait: bool = True


@dataclasses.dataclass(frozen=True)
class HandOver:
    requests: tuple[str, ...] = ()
    say: str = DEFAULT_ACKNOWLEDGEMENT


@dataclasses.dataclass(frozen=True)
class Say:
    text: str
    over_user: bool = False
    wait: bool = True


@dataclasses.dataclass(frozen=True)
class End:
    reason: str = DEFAULT_END_REASON


@dataclasses.dataclass(frozen=True)
class Drop:
    pass


type Step = (
    WaitForSpeech
    | WaitForSilence
    | WaitForResult
    | WaitForCue
    | Wait
    | Transcribe
    | HandOver
    | Say
    | End
    | Drop
)


@dataclasses.dataclass(frozen=True)
class Speak:
    say: str = ""


@dataclasses.dataclass(frozen=True)
class Ignore:
    pass


@dataclasses.dataclass(frozen=True)
class CutOff:
    after_words: int = DEFAULT_CUT_AFTER_WORDS
    user_says: str = DEFAULT_INTERRUPTION


@dataclasses.dataclass(frozen=True)
class TalkOver:
    user_says: str


type Reaction = Speak | Ignore | CutOff | TalkOver


@dataclasses.dataclass(frozen=True)
class UsedUp:
    resets_at: int | None = None
    voice_limit_message: str | None = None


@dataclasses.dataclass(frozen=True)
class NotSignedIn:
    pass


type Refusal = UsedUp | NotSignedIn


def conversation_about(heard: str) -> tuple[Step, ...]:
    return (WaitForSpeech(), Transcribe(heard), WaitForSilence(), HandOver())


@dataclasses.dataclass(frozen=True)
class Script:
    steps: tuple[Step, ...]
    results: tuple[Reaction, ...] = ()
    commentary: tuple[Reaction, ...] = ()
    refusal: Refusal | None = None
    answers_after: float = 0.0
    interruptible: bool = True
    repeat: bool = False

    def __post_init__(self) -> None:
        heard_user = False
        for step in self.steps:
            heard_user = heard_user or isinstance(step, Transcribe)
            if isinstance(step, HandOver) and not heard_user:
                msg = "A 'hand_over' step needs an earlier 'transcribe' step."
                raise ValueError(msg)


DEFAULT_SCRIPT = Script(steps=conversation_about(DEFAULT_HEARD), repeat=True)
