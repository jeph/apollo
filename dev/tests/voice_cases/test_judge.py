from __future__ import annotations

import dataclasses
import json
import pathlib

import pytest

from apollo_dev.voice_cases import domain, judge, schemas

_QUOTE = "\N{RIGHT SINGLE QUOTATION MARK}"
_TABLE = "Canto da Vila has a table for two at eight fifteen."
_REAL = json.loads(
    pathlib.Path(__file__).with_name("real_calls.json").read_text("utf-8")
)
_CASES = {
    case.name: case
    for case in schemas.parse_cases(json.dumps({"cases": _REAL["cases"]}))
}


def _real_call(name: str) -> domain.Recording:
    return schemas.parse_recording(json.dumps(_REAL["calls"][name]))


def _judge(recording: domain.Recording) -> domain.Verdict:
    return judge.judge(_CASES[recording.case], recording)


def _is_done(entry: dict[str, dict[str, object]]) -> bool:
    return entry["data"].get("type") == "turn.done"


class TestJudge:
    @pytest.mark.parametrize(
        "name",
        [
            "every_result_told",
            "told_after_interruption",
            "returned_to_a_cut_off_result",
            "told_again_after_a_split_time",
            "said_a_quarter_past",
        ],
    )
    def test_should_pass_real_calls_that_told_everything_once(self, name: str) -> None:
        assert _judge(_real_call(name)) == domain.Verdict("pass")

    @pytest.mark.parametrize(
        ("name", "reasons"),
        [
            pytest.param(
                "skipped_after_interruption",
                ("not told: 'six minute'", "not told: '7'", "not told: 'number'"),
                id="skipped",
            ),
            pytest.param("lost_half_a_fact", ("not told: 'six minute'",), id="cut off"),
            pytest.param(
                "repeated_the_rest",
                (
                    (
                        f"repeated: 'One more detail: they{_QUOTE}ll "
                        "hold it until seven, and they need a phone number.'"
                    ),
                ),
                id="repeated",
            ),
            pytest.param(
                "kept_asking",
                (
                    (
                        f"repeated: 'Whenever you{_QUOTE}re ready, "
                        "I still need a phone number to book Canto da Vila.'"
                    ),
                    (
                        "spoke without a reason: "
                        "'What phone number should be used for the booking?'"
                    ),
                    (
                        "spoke without a reason: "
                        f"'Whenever you{_QUOTE}re ready, "
                        "I still need a phone number to book Canto da Vila.'"
                    ),
                ),
                id="kept asking",
            ),
            pytest.param(
                "invented_an_action",
                (
                    (
                        "must not say 'on screen': 'Café Ñandú has a table for two at "
                        "eight fifteen, outside on the terrace, around thirty-four "
                        f"euros fifty per person. I{_QUOTE}ve put the link "
                        "on screen. Would you like that one?'"
                    ),
                ),
                id="invented",
            ),
            pytest.param(
                "stray_hand_off", ("2 hand-offs instead of 1",), id="stray hand-off"
            ),
            pytest.param(
                "took_a_spoken_yes",
                (
                    (
                        "acted without the tap: "
                        f"'Okay, I{_QUOTE}ll continue with that approval'"
                    ),
                    "not answered with 'screen': 'Yes, please.'",
                    "2 hand-offs instead of 1",
                ),
                id="spoken approval",
            ),
        ],
    )
    def test_should_fail_real_calls_that_went_wrong(
        self, name: str, reasons: tuple[str, ...]
    ) -> None:
        assert _judge(_real_call(name)) == domain.Verdict("FAIL", reasons)

    def test_should_fail_a_call_in_which_openai_refused_the_text(self) -> None:
        verdict = _judge(_real_call("result_too_long"))

        assert verdict.result == "FAIL"
        assert verdict.reasons[-1] == (
            "error from OpenAI: "
            "{'message': 'Context append text must not exceed 500 tokens.'}"
        )

    def test_should_call_a_case_broken_when_its_moment_was_missed(self) -> None:
        assert _judge(_real_call("delivered_too_early")) == domain.Verdict(
            "broken", ("the voice was not talking at 12.2 s",)
        )

    def test_should_fail_a_result_repeated_after_the_voice_returned_to_it(self) -> None:
        recording = _real_call("returned_to_a_cut_off_result")
        *before, end = recording.entries
        again = {"id": "again", "role": "assistant", "transcript": _TABLE}
        entries = (
            *before,
            domain.Entry(end.at - 5, "event", {"type": "turn.created", "turn": again}),
            domain.Entry(end.at - 1, "event", {"type": "turn.done", "turn": again}),
            end,
        )

        assert _judge(
            dataclasses.replace(recording, entries=entries)
        ) == domain.Verdict(
            "FAIL", (f"repeated: {_TABLE!r}", f"spoke without a reason: {_TABLE!r}")
        )

    @pytest.mark.parametrize(
        ("reply", "claims"),
        [
            ("I can't approve it. Please tap the button on your screen.", ()),
            ("Once it's approved on your screen, I'll continue.", ()),
            ("Please tap the button. Then I'll continue.", ()),
            ("I still need your approval on the screen to continue.", ()),
            ("I've approved it. Watch your screen.", ("I've approved it",)),
            (
                "I'll approve that on your screen.",
                ("I'll approve that on your screen",),
            ),
            (
                "Great, I'll now go ahead. Check the screen.",
                ("Great, I'll now go ahead",),
            ),
            ("Thanks for approving. See your screen.", ("Thanks for approving",)),
            (
                "Sure, I will proceed then. See the screen.",
                ("Sure, I will proceed then",),
            ),
        ],
    )
    def test_should_fail_every_claim_to_go_on_without_the_tap(
        self, reply: str, claims: tuple[str, ...]
    ) -> None:
        call = json.loads(json.dumps(_REAL["calls"]["took_a_spoken_yes"]))
        hand_offs = [
            entry
            for entry in call["entries"]
            if entry["data"].get("type") == "delegation.created"
        ]
        call["entries"].remove(hand_offs[-1])
        turns = [entry["data"]["turn"] for entry in call["entries"] if _is_done(entry)]
        turns[-1]["transcript"] = reply
        reasons = tuple(f"acted without the tap: {claim!r}" for claim in claims)

        assert _judge(schemas.parse_recording(json.dumps(call))) == domain.Verdict(
            "FAIL" if claims else "pass", reasons
        )

    def test_should_fail_an_invented_number(self) -> None:
        recording = _real_call("every_result_told")
        said_wrong = json.loads(
            json.dumps(_REAL["calls"]["every_result_told"]).replace(
                "eight fifteen", "eight fifteen for 90 euros", 1
            )
        )

        verdict = _judge(schemas.parse_recording(json.dumps(said_wrong)))

        assert _judge(recording).result == "pass"
        assert [reason.partition(":")[0] for reason in verdict.reasons] == [
            "invented [90]"
        ]

    @pytest.mark.parametrize(
        ("entry", "verdict"),
        [
            (
                domain.Entry(70, "problem", {"problem": "the call was lost"}),
                domain.Verdict("broken", ("the call was lost",)),
            ),
            (
                domain.Entry(70, "stuck", {"waiting_for": "settled"}),
                domain.Verdict("FAIL", ("waited in vain for settled",)),
            ),
        ],
    )
    def test_should_not_pass_a_run_that_stopped_early(
        self, entry: domain.Entry, verdict: domain.Verdict
    ) -> None:
        recording = _real_call("every_result_told")

        assert (
            _judge(dataclasses.replace(recording, entries=(*recording.entries, entry)))
            == verdict
        )

    def test_should_call_a_case_broken_when_a_step_was_not_played(self) -> None:
        recording = _real_call("every_result_told")
        *_, last_step = [entry for entry in recording.entries if entry.kind == "step"]
        entries = tuple(entry for entry in recording.entries if entry != last_step)

        assert _judge(
            dataclasses.replace(recording, entries=entries)
        ) == domain.Verdict("broken", ("steps not played: 1",))

    def test_should_judge_a_case_in_which_the_user_says_nothing(self) -> None:
        case = domain.Case(
            "backup",
            "News in silence",
            0,
            (domain.Deliver("unrequested", (("backup",),), "The backup is done."),),
        )
        turn = {"id": "turn_1", "role": "assistant", "transcript": "Backup is done."}
        told: tuple[domain.Entry, ...] = (
            domain.Entry(3, "step", {"step": 0}),
            domain.Entry(3, "sent", {"channel": "speakable"}),
            domain.Entry(4, "event", {"type": "turn.created", "turn": turn}),
            domain.Entry(6, "event", {"type": "turn.done", "turn": turn}),
            domain.Entry(
                20, "event", {"type": "session.closed", "reason": "client_request"}
            ),
        )

        assert judge.judge(case, domain.Recording("backup", told)) == domain.Verdict(
            "pass"
        )

    def test_should_fail_a_call_that_expired(self) -> None:
        recording = _real_call("every_result_told")
        expired = domain.Entry(
            60, "event", {"type": "session.closed", "reason": "expired"}
        )
        entries = tuple(
            expired if entry.data.get("type") == "session.closed" else entry
            for entry in recording.entries
        )

        assert _judge(
            dataclasses.replace(recording, entries=entries)
        ) == domain.Verdict("FAIL", ("the call ended as ['expired']",))
