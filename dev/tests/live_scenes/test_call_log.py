from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import call_log
from apollo_dev.voice import domain as voice_domain

if TYPE_CHECKING:
    from collections.abc import Mapping


def _call(
    received: tuple[Mapping[str, object], ...] = (),
    sent: tuple[Mapping[str, object], ...] = (),
) -> voice_domain.VoiceCall:
    return voice_domain.VoiceCall(
        id="rtc_1",
        state="active",
        ended_by=None,
        headers={},
        session={},
        audio=voice_domain.ReceivedAudio(0.0, 0.0, 0.0),
        received=_logged(received),
        sent=_logged(sent),
    )


def _logged(
    messages: tuple[Mapping[str, object], ...],
) -> tuple[voice_domain.LoggedMessage, ...]:
    return tuple(voice_domain.LoggedMessage(1.0, message) for message in messages)


def _turn(role: str, transcript: str, kind: str = "turn.done") -> Mapping[str, object]:
    return {"type": kind, "turn": {"role": role, "transcript": transcript}}


def _append(channel: str, text: str) -> Mapping[str, object]:
    return {
        "type": "delegation.context.append",
        "channel": channel,
        "content": [{"type": "input_text", "text": text}],
    }


def test_should_tell_only_what_the_voice_finished_saying() -> None:
    call = _call(
        sent=(
            _turn("assistant", " It", kind="turn.created"),
            _turn("user", " Is it here?"),
            _turn("assistant", " It is here."),
        )
    )

    assert call_log.told(call) == ("It is here.",)


def test_should_separate_what_the_voice_is_to_say_from_what_it_is_to_know() -> None:
    call = _call(
        received=(
            {"type": "session.update", "session": {}},
            _append("speakable", "It is here."),
            _append("commentary", "Hermes is searching."),
        )
    )

    assert (
        call_log.given(call, "speakable"),
        call_log.given(call, "commentary"),
    ) == (("It is here.",), ("Hermes is searching.",))
