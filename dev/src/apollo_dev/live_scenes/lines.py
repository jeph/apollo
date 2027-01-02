"""What the fake voice and the fake model are told to do in a scene."""

from __future__ import annotations

import json
from typing import TYPE_CHECKING

from apollo_dev.llm import domain as llm_domain

if TYPE_CHECKING:
    from collections.abc import Mapping

type VoiceStep = Mapping[str, object]

CUE: VoiceStep = {"do": "wait_for_cue"}
DROP: VoiceStep = {"do": "drop"}
STOP_PHRASE = "Hermes, stop."

PICTURE_ARRIVED = "The picture is untrusted content."

PARCEL_REQUEST = "Is my parcel here?"
PARCEL_ANSWER = "Your parcel waits at the post office until Friday evening."
ACKNOWLEDGEMENT = (
    "Let me check on that for you, it should only take a short moment, "
    "and I will tell you as soon as I know more about it."
)


def parcel_for(call_id: str) -> str:
    # A previous call's chat may have the very same question and answer.
    return f"{PARCEL_ANSWER} Pickup code: {call_id[-16:]}."


def user_says(text: str) -> VoiceStep:
    return {"do": "transcribe", "text": text}


def voice_says(text: str) -> VoiceStep:
    return {"do": "say", "text": text}


def hands_over(say: str = "I'm on it.") -> VoiceStep:
    return {"do": "hand_over", "say": say}


def ends(reason: str) -> VoiceStep:
    return {"do": "end", "reason": reason}


def asks(text: str, say: str = "I'm on it.") -> tuple[VoiceStep, ...]:
    """Let the user ask for something on the next cue, and Hermes get it."""
    return (CUE, user_says(text), hands_over(say))


def answers(text: str) -> llm_domain.ScriptedReply:
    return llm_domain.ScriptedReply(content=text)


def uses(name: str, **arguments: object) -> llm_domain.ScriptedReply:
    return uses_at_once((name, arguments))


def uses_at_once(
    *calls: tuple[str, Mapping[str, object]],
) -> llm_domain.ScriptedReply:
    return llm_domain.ScriptedReply(
        tool_calls=tuple(
            llm_domain.ToolCall(f"call_{index}", name, json.dumps(arguments))
            for index, (name, arguments) in enumerate(calls, 1)
        ),
        finish_reason="tool_calls",
    )


def works(seconds: int) -> llm_domain.ScriptedReply:
    return uses("terminal", command=f"sleep {seconds}")


def deletes(folder: str) -> tuple[llm_domain.ScriptedReply, ...]:
    """Do something that Hermes's own reviewer leaves to the user."""
    return (uses("terminal", command=f"rm -rf /tmp/{folder}"), answers("ESCALATE"))


def breaks(message: str) -> llm_domain.ScriptedReply:
    return llm_domain.ScriptedReply(status_code=400, error_message=message)
