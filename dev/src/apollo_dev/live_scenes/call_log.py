from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from apollo_dev.voice import domain as voice_domain


def told(call: voice_domain.VoiceCall) -> tuple[str, ...]:
    """Return what the voice said, one text for each of its turns."""
    texts: list[str] = []
    for entry in call.sent:
        match entry.message:
            case {
                "type": "turn.done",
                "turn": {"role": "assistant", "transcript": str(text)},
            }:
                texts.append(text.strip())
            case _:
                pass
    return tuple(texts)


def given(call: voice_domain.VoiceCall, channel: str) -> tuple[str, ...]:
    """Return what the app gave the voice to say or to know."""
    texts: list[str] = []
    for entry in call.received:
        match entry.message:
            case {"channel": str(used), "content": [{"text": str(text)}, *_]} if (
                used == channel
            ):
                texts.append(text)
            case _:
                pass
    return tuple(texts)


def sent_types(call: voice_domain.VoiceCall) -> tuple[str, ...]:
    return tuple(str(entry.message.get("type")) for entry in call.received)
