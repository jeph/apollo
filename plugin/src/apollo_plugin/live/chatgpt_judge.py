from __future__ import annotations

import collections
import json
from typing import TYPE_CHECKING

import pydantic

from apollo_plugin.live import call_context, domain, fast_model, telling_prompt

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

JUDGE_TIMEOUT_SECONDS = 3.0
MAX_JUDGEMENTS_PER_MINUTE = 10

_MINUTE_SECONDS = 60
_TASK_NAME = "judgement"
_FULL = fast_model.Task(
    _TASK_NAME, telling_prompt.FULL_INSTRUCTIONS, telling_prompt.FULL_SCHEMA
)
_SUMMARY = fast_model.Task(
    _TASK_NAME, telling_prompt.SUMMARY_INSTRUCTIONS, telling_prompt.SUMMARY_SCHEMA
)
_SPEAKERS = {
    call_context.Speaker.VOICE: telling_prompt.ASSISTANT,
    call_context.Speaker.USER: telling_prompt.USER,
}


class _Verdict(pydantic.BaseModel):
    model_config = pydantic.ConfigDict(strict=True, hide_input_in_errors=True)


class _FullVerdict(_Verdict):
    is_told: bool = pydantic.Field(alias=telling_prompt.TOLD)


class _SummaryVerdict(_Verdict):
    is_outcome_told: bool = pydantic.Field(alias=telling_prompt.OUTCOME_TOLD)
    is_to_do_told: bool = pydantic.Field(alias=telling_prompt.TO_DO_TOLD)


class ChatGptJudge:
    def __init__(
        self,
        model: fast_model.FastModel,
        *,
        monotonic_seconds: Callable[[], float],
    ) -> None:
        self._model = model
        self._monotonic_seconds = monotonic_seconds
        self._asked_at = collections.deque[float](maxlen=MAX_JUDGEMENTS_PER_MINUTE)

    async def was_told(self, telling: domain.Telling) -> bool:
        self._count()
        content = [{"type": "input_text", "text": _as_json(telling)}]
        if telling.is_summary:
            return await self._model.ask(_SUMMARY, content, _read_summary)
        return await self._model.ask(_FULL, content, _read_full)

    def _count(self) -> None:
        now = self._monotonic_seconds()
        is_full = len(self._asked_at) == MAX_JUDGEMENTS_PER_MINUTE
        if is_full and now - self._asked_at[0] < _MINUTE_SECONDS:
            msg = "Too many judgements in a minute."
            raise domain.RefusedError(msg)
        self._asked_at.append(now)


def _as_json(telling: domain.Telling) -> str:
    said = [_line(line) for line in telling.said]
    data = {telling_prompt.RESULT: telling.text, telling_prompt.SAID: said}
    return json.dumps(data, ensure_ascii=False)


def _line(line: domain.SaidLine) -> Mapping[str, object]:
    said: dict[str, object] = {
        telling_prompt.WHO: _SPEAKERS[line.speaker],
        telling_prompt.TEXT: line.text,
    }
    if line.is_cut_off:
        said[telling_prompt.CUT_OFF] = True
    return said


def _read_full(output: object) -> bool:
    return _FullVerdict.model_validate(output).is_told


def _read_summary(output: object) -> bool:
    verdict = _SummaryVerdict.model_validate(output)
    return verdict.is_outcome_told and verdict.is_to_do_told
