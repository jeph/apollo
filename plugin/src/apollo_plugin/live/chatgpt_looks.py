from __future__ import annotations

import base64
import functools
import json
from typing import TYPE_CHECKING

import pydantic

from apollo_plugin.live import domain, fast_model, look_prompt, screen_text

if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence

NOTE_TIMEOUT_SECONDS = 15.0
ANSWER_TIMEOUT_SECONDS = 8.0
LEFT_OUT = f"The screen also has {look_prompt.GIVES_ORDERS}. It was left out here."
LEFT_OUT_OF_NOTE = f"{LEFT_OUT} It may have been the last message."
SHOWS_MORE = "The screen shows more than this note."

_TASK_NAME = "look"


class _Reading(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(strict=True, hide_input_in_errors=True)
    passages: list[str] = pydantic.Field(alias=look_prompt.AIMED_AT_ASSISTANTS)


class _Note(_Reading):
    text: str = pydantic.Field(alias=look_prompt.NOTE)
    leaves_out_rows: bool = pydantic.Field(alias=look_prompt.LEAVES_OUT_ROWS)


class _Answer(_Reading):
    request: str = pydantic.Field(alias=look_prompt.REQUEST)
    evidence: str = pydantic.Field(alias=look_prompt.EVIDENCE)
    is_shown: bool = pydantic.Field(alias=look_prompt.SHOWN)
    text: str = pydantic.Field(alias=look_prompt.ANSWER)


class ChatGptLooks:
    def __init__(
        self, *, notes: fast_model.FastModel, answers: fast_model.FastModel
    ) -> None:
        self._notes = notes
        self._answers = answers

    async def describe(self, jpeg: bytes, *, agent_name: str) -> str | None:
        task = fast_model.Task(
            _TASK_NAME,
            look_prompt.note_instructions(agent_name),
            look_prompt.NOTE_SCHEMA,
        )
        names = look_prompt.assistant_names(agent_name)
        return await self._notes.ask(
            task,
            _content(jpeg, look_prompt.NOTE_ASK),
            functools.partial(_read_note, names),
        )

    async def answer(
        self, question: str, jpeg: bytes, *, agent_name: str
    ) -> str | None:
        task = fast_model.Task(
            _TASK_NAME,
            look_prompt.answer_instructions(agent_name),
            look_prompt.ANSWER_SCHEMA,
        )
        words = f"The user says: {json.dumps(question, ensure_ascii=False)}"
        names = look_prompt.assistant_names(agent_name)
        return await self._answers.ask(
            task, _content(jpeg, words), functools.partial(_read_answer, names)
        )


def _content(jpeg: bytes, words: str) -> list[Mapping[str, object]]:
    picture = f"data:image/jpeg;base64,{base64.b64encode(jpeg).decode()}"
    return [
        {"type": "input_image", "image_url": picture},
        {"type": "input_text", "text": words},
    ]


def _read_note(assistant_names: Sequence[str], output: object) -> str | None:
    note = _Note.model_validate(output)
    kept = screen_text.without_orders(
        note.text,
        note.passages,
        assistant_names=assistant_names,
        marker=look_prompt.LEFT_OUT_HERE,
    )
    has_orders = bool(note.passages) or not kept.is_complete
    hint = LEFT_OUT_OF_NOTE if has_orders else ""
    if note.leaves_out_rows or not _fits(kept.text, hint):
        hint = f"{SHOWS_MORE} {hint}".strip()
    return _with_hint(kept.text, hint) or None


def _read_answer(assistant_names: Sequence[str], output: object) -> str | None:
    answer = _Answer.model_validate(output)
    if answer.request != look_prompt.ASKS_ABOUT_THE_SCREEN or not answer.is_shown:
        return None
    # Hermes would read the listed orders on the screen itself.
    if not answer.evidence.strip() and not answer.passages:
        return None
    kept = screen_text.without_orders(
        answer.text, answer.passages, assistant_names=assistant_names
    )
    if kept.is_complete or not kept.text or look_prompt.GIVES_ORDERS in kept.text:
        return screen_text.shortened(kept.text, domain.MAX_LOOK_TEXT_BYTES) or None
    return _with_hint(kept.text, LEFT_OUT)


def _fits(text: str, hint: str) -> bool:
    return len(text.encode()) <= _room_beside(hint)


def _room_beside(hint: str) -> int:
    return domain.MAX_LOOK_TEXT_BYTES - (len(hint) + 1 if hint else 0)


def _with_hint(text: str, hint: str) -> str:
    room = _room_beside(hint)
    return f"{screen_text.shortened(text, room)} {hint}".strip()
