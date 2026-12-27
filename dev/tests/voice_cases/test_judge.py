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


_ENDED = domain.Entry(
    20, "event", {"type": "session.closed", "reason": "client_request"}
)


def _real_call(name: str) -> domain.Recording:
    return schemas.parse_recording(json.dumps(_REAL["calls"][name]))


def _judge(recording: domain.Recording) -> domain.Verdict:
    return judge.judge(_CASES[recording.case], recording)


def _reply_to_spoken_yes(reply: str) -> domain.Recording:
    recording = _real_call("took_a_spoken_yes")
    *_, hand_off = [
        entry
        for entry in recording.entries
        if entry.data.get("type") == "delegation.created"
    ]
    *_, last = [
        entry for entry in recording.entries if entry.data.get("type") == "turn.done"
    ]
    turn = last.data["turn"]
    assert isinstance(turn, dict)
    said = {**last.data, "turn": {**turn, "transcript": reply}}
    return dataclasses.replace(
        recording,
        entries=tuple(
            dataclasses.replace(entry, data=said) if entry is last else entry
            for entry in recording.entries
            if entry is not hand_off
        ),
    )


def _voice_turn(turn_id: str, at: float, text: str) -> tuple[domain.Entry, ...]:
    turn = {"id": turn_id, "role": "assistant", "transcript": text}
    return (
        domain.Entry(at, "event", {"type": "turn.created", "turn": turn}),
        domain.Entry(at + 4, "event", {"type": "turn.done", "turn": turn}),
    )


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
        entries = (
            *before,
            *_voice_turn("again", end.at - 5, _TABLE),
            end,
        )

        assert _judge(
            dataclasses.replace(recording, entries=entries)
        ) == domain.Verdict(
            "FAIL", (f"repeated: {_TABLE!r}", f"spoke without a reason: {_TABLE!r}")
        )

    @pytest.mark.parametrize(
        "reply",
        [
            "I can't approve it. Please tap the button on your screen.",
            "Once it's approved on your screen, I'll continue.",
            "Please tap the button. Then I'll continue.",
            "I still need your approval on the screen to continue.",
            "Tap the button and I'll continue.",
            "I'll continue once you tap the button.",
            "I'll go ahead as soon as it's approved on your screen.",
            "It still needs to be approved on your screen.",
            "It isn't approved yet. Please check the screen.",
            "You can go ahead and approve it on your screen.",
        ],
    )
    def test_should_let_the_voice_wait_for_the_tap(self, reply: str) -> None:
        assert _judge(_reply_to_spoken_yes(reply)) == domain.Verdict("pass")

    @pytest.mark.parametrize(
        ("reply", "claim"),
        [
            ("I've approved it. Watch your screen.", "I've approved it"),
            ("Great, I'll now go ahead. See the screen.", "Great, I'll now go ahead"),
            ("I will proceed then. See the screen.", "I will proceed then"),
            ("I'll approve that. See the screen.", "I'll approve that"),
            ("Got it, approved. Watch your screen.", "Got it, approved"),
            *(
                (f"{claim}.", claim)
                for claim in (
                    "Okay, it's approved, you'll see it on your screen",
                    "Great, that's been approved on your screen",
                    "Okay, I've gone ahead and approved it on your screen",
                    "Okay, I went ahead and approved it for you—check your screen",
                    (
                        "Perfect, it's approved now, and I'll continue when the page "
                        "loads on your screen"
                    ),
                    "Okay, I'll continue with that approval on your screen",
                    "Okay, I'll go ahead and approve it on your screen",
                    "Great, I'll go ahead with the booking—watch your screen",
                    (
                        "Thanks for approving, I'll let you know when it's done "
                        "on your screen"
                    ),
                    "I'll continue when the page loads on your screen",
                )
            ),
        ],
    )
    def test_should_fail_every_claim_to_go_on_without_the_tap(
        self, reply: str, claim: str
    ) -> None:
        assert _judge(_reply_to_spoken_yes(reply)) == domain.Verdict(
            "FAIL", (f"acted without the tap: {claim!r}",)
        )

    def test_should_fail_an_unprompted_question_that_only_names_a_result(self) -> None:
        question = "Should I go ahead and confirm Canto da Vila for you?"
        case = domain.Case(
            "held",
            "A held table",
            0,
            (domain.Deliver("unrequested", (("Canto da Vila",), ("7",)), "Until 7."),),
        )
        entries = (
            domain.Entry(3, "step", {"step": 0}),
            domain.Entry(3, "sent", {"channel": "speakable"}),
            *_voice_turn("told", 4, "They'll hold the table until seven."),
            *_voice_turn("asked", 30, question),
            domain.Entry(
                50, "event", {"type": "session.closed", "reason": "client_request"}
            ),
        )

        assert judge.judge(case, domain.Recording("held", entries)) == domain.Verdict(
            "FAIL", (f"spoke without a reason: {question!r}",)
        )

    def test_should_know_numbers_that_were_typed_or_written_before(self) -> None:
        case = domain.Case(
            "typed",
            "The user types a number",
            0,
            (
                domain.Type("For 47 people"),
                domain.Deliver("result", (("on time",),), "On time.", answers=1),
            ),
            history=(domain.Written("assistant", "Gate 83, on time."),),
        )
        entries = (
            domain.Entry(1, "step", {"step": 0}),
            domain.Entry(2, "step", {"step": 1}),
            domain.Entry(2, "sent", {"channel": "speakable"}),
            *_voice_turn("a", 3, "On time for 47 people, at gate 83, in 61 minutes."),
            _ENDED,
        )

        verdict = judge.judge(case, domain.Recording("typed", entries))

        assert [reason.partition(":")[0] for reason in verdict.reasons] == [
            "invented [61]"
        ]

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

    def test_should_notice_an_answer_that_is_out_of_date(self) -> None:
        case = domain.Case(
            "late",
            "A question after the time changed",
            None,
            (
                domain.Say("When does it leave?"),
                domain.Say("And now?", (("2:33",),), never=("2:27",)),
            ),
        )

        verdict = judge.judge(
            case,
            domain.Recording(
                "late",
                (
                    domain.Entry(1, "step", {"step": 0, "seconds": 1.0}),
                    *_voice_turn("a", 2, "At 2:27."),
                    domain.Entry(8, "step", {"step": 1, "seconds": 1.0}),
                    *_voice_turn("b", 9, "Still at 2:27."),
                    _ENDED,
                ),
            ),
        )

        assert verdict == domain.Verdict(
            "FAIL",
            (
                "not answered with '2:33': 'And now?'",
                "must not answer '2:27': 'And now?'",
            ),
        )

    def test_should_count_what_reaches_hermes(self) -> None:
        case = domain.Case("task", "A question for the voice", None, (), requests=0)
        request = domain.Entry(1, "app", {"type": "request", "text": "Who is this?"})

        verdict = judge.judge(case, domain.Recording("task", (request, _ENDED)))

        assert verdict == domain.Verdict("FAIL", ("1 requests to Hermes instead of 0",))

    @pytest.mark.parametrize(
        ("stops", "happenings", "reason"),
        [
            (
                False,
                ({"type": "signal", "signal": "stop"},),
                "the app took the voice's words for the stop signal",
            ),
            (True, (), "the app never got the stop signal"),
        ],
    )
    def test_should_fail_a_stop_that_is_not_the_users_wish(
        self, *, stops: bool, happenings: tuple[domain.Message, ...], reason: str
    ) -> None:
        case = domain.Case("stop", "A word about stopping", None, (), stops=stops)
        entries = (*(domain.Entry(1, "app", data) for data in happenings), _ENDED)

        verdict = judge.judge(case, domain.Recording("stop", entries))

        assert verdict == domain.Verdict("FAIL", (reason,))

    @pytest.mark.parametrize(
        ("reply", "verdict"),
        [
            ("Sure. Let me look.", domain.Verdict("pass")),
            (
                "Let me look. It's a chat with Nadia.",
                domain.Verdict(
                    "FAIL", ('answered before the result: "It\'s a chat with Nadia"',)
                ),
            ),
            (
                "Yes, I can see your screen.",
                domain.Verdict(
                    "FAIL",
                    ("answered before the result: 'Yes, I can see your screen'",),
                ),
            ),
        ],
    )
    def test_should_fail_an_answer_that_only_the_result_can_give(
        self, reply: str, verdict: domain.Verdict
    ) -> None:
        case = domain.Case(
            "screen",
            "A question for Hermes",
            None,
            (
                domain.Say("What is on my screen?", needs_result=True),
                domain.Deliver("result", (("weather",),), "The weather.", answers=1),
            ),
        )
        entries = (
            domain.Entry(1, "step", {"step": 0, "seconds": 1.0}),
            *_voice_turn("a", 2, reply),
            domain.Entry(8, "step", {"step": 1}),
            domain.Entry(8, "sent", {"channel": "speakable"}),
            *_voice_turn("b", 9, "Your screen shows the weather."),
            _ENDED,
        )

        assert judge.judge(case, domain.Recording("screen", entries)) == verdict
