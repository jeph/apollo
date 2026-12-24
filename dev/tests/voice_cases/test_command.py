from __future__ import annotations

import io
import json
import pathlib

import pytest

from apollo_dev.fakes import domain as fakes_domain
from apollo_dev.voice_cases import command, domain

_REAL = json.loads(
    pathlib.Path(__file__).with_name("real_calls.json").read_text("utf-8")
)


def _save(folder: pathlib.Path, **names: str) -> domain.Options:
    cases_file = folder / "cases" / "mine.json"
    cases_file.parent.mkdir()
    cases_file.write_text(json.dumps({"cases": _REAL["cases"]}), "utf-8")
    for file_name, call in names.items():
        path = folder / f"{file_name.replace('_', '-')}.json"
        path.write_text(json.dumps(_REAL["calls"][call]), "utf-8")
    return domain.Options(cases_file=cases_file)


class TestJudgeAgain:
    def test_should_show_a_table_and_keep_a_readable_transcript(
        self, tmp_path: pathlib.Path
    ) -> None:
        options = _save(
            tmp_path,
            interrupt_1="told_after_interruption",
            interrupt_2="lost_half_a_fact",
            together_1="every_result_told",
        )
        out = io.StringIO()

        code = command.judge_again(tmp_path, options, out)

        assert code == 1
        assert out.getvalue().splitlines() == [
            "interrupt 1: pass",
            "interrupt 2: FAIL",
            "    not told: 'six minute'",
            "together 1: pass",
            "",
            "case       1       2       passed",
            "interrupt  pass    FAIL    1 of 2",
            "together   pass            1 of 1",
            "",
            f"0.0 minutes of calls. Recordings: {tmp_path}",
        ]
        transcript = (tmp_path / "interrupt-2.txt").read_text("utf-8")
        assert "VOICE: Canto da Vila" in transcript
        assert transcript.endswith("FAIL\nnot told: 'six minute'\n")

    def test_should_succeed_only_when_every_call_passed(
        self, tmp_path: pathlib.Path
    ) -> None:
        options = _save(tmp_path, together_1="every_result_told")

        assert command.judge_again(tmp_path, options, io.StringIO()) == 0

    def test_should_refuse_an_unknown_case(self, tmp_path: pathlib.Path) -> None:
        with pytest.raises(fakes_domain.SchemaError, match="Unknown case nap"):
            command.judge_again(tmp_path, domain.Options(names=("nap",)), io.StringIO())
