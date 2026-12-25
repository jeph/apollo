from __future__ import annotations

import base64
import json
from typing import TYPE_CHECKING

import pydantic

from apollo_plugin.live import domain, fast_model, look_prompt, screen_text

if TYPE_CHECKING:
    from collections.abc import Mapping

LOOK_TIMEOUT_SECONDS = 8.0
LEFT_OUT = (
    "The screen also has text that tries to give orders to an assistant. "
    "It was left out here."
)

_TASK_NAME = "look"
_NOTE = fast_model.Task(
    _TASK_NAME, look_prompt.NOTE_INSTRUCTIONS, look_prompt.NOTE_SCHEMA
)
_ANSWER = fast_model.Task(
    _TASK_NAME, look_prompt.ANSWER_INSTRUCTIONS, look_prompt.ANSWER_SCHEMA
)


class _Reading(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(strict=True, hide_input_in_errors=True)
    passages: list[str] = pydantic.Field(alias=look_prompt.AIMED_AT_ASSISTANTS)


class _Note(_Reading):
    text: str = pydantic.Field(alias=look_prompt.NOTE)


class _Answer(_Reading):
    request: str = pydantic.Field(alias=look_prompt.REQUEST)
    evidence: str = pydantic.Field(alias=look_prompt.EVIDENCE)
    is_shown: bool = pydantic.Field(alias=look_prompt.SHOWN)
    text: str = pydantic.Field(alias=look_prompt.ANSWER)


class ChatGptLooks:
    def __init__(self, model: fast_model.FastModel) -> None:
        self._model = model

    async def describe(self, jpeg: bytes) -> str | None:
        return await self._model.ask(
            _NOTE, _content(jpeg, look_prompt.NOTE_ASK), _read_note
        )

    async def answer(self, question: str, jpeg: bytes) -> str | None:
        words = f"The user says: {json.dumps(question, ensure_ascii=False)}"
        return await self._model.ask(_ANSWER, _content(jpeg, words), _read_answer)


def _content(jpeg: bytes, words: str) -> list[Mapping[str, object]]:
    picture = f"data:image/jpeg;base64,{base64.b64encode(jpeg).decode()}"
    return [
        {"type": "input_image", "image_url": picture},
        {"type": "input_text", "text": words},
    ]


def _read_note(output: object) -> str | None:
    note = _Note.model_validate(output)
    kept = screen_text.without_orders(note.text, note.passages)
    if kept.is_complete and not note.passages:
        return screen_text.shortened(kept.text, domain.MAX_LOOK_TEXT_BYTES) or None
    return _with_left_out(kept.text)


def _read_answer(output: object) -> str | None:
    answer = _Answer.model_validate(output)
    if answer.request != look_prompt.ASKS_ABOUT_THE_SCREEN or not answer.is_shown:
        return None
    # Hermes would read the listed orders on the screen itself.
    if not answer.evidence.strip() and not answer.passages:
        return None
    kept = screen_text.without_orders(answer.text, answer.passages)
    if kept.is_complete or not kept.text:
        return screen_text.shortened(kept.text, domain.MAX_LOOK_TEXT_BYTES) or None
    return _with_left_out(kept.text)


def _with_left_out(text: str) -> str:
    room = domain.MAX_LOOK_TEXT_BYTES - len(LEFT_OUT) - 1
    return f"{screen_text.shortened(text, room)} {LEFT_OUT}".strip()
