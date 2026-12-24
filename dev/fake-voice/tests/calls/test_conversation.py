from __future__ import annotations

import itertools

import pytest

from apollo_fake_voice.calls import conversation, events, scripts

STARTED = events.SessionStarted("rtc_1", expires_at=1_800_000_000)
SILENCE = conversation.Hearing(has_audio=True, is_speaking=False)
SPEECH = conversation.Hearing(has_audio=True, is_speaking=True)
NO_AUDIO = conversation.Hearing(has_audio=False, is_speaking=False)


class CountingIds:
    def __init__(self) -> None:
        self._numbers = itertools.count(1)

    def next_id(self, prefix: str) -> str:
        return f"{prefix}_{next(self._numbers)}"


def talk(*steps: scripts.Step) -> conversation.Conversation:
    return conversation.Conversation(
        scripts.Script(steps=steps), CountingIds(), STARTED
    )


def run(
    talking: conversation.Conversation,
    ticks: int,
    hearing: conversation.Hearing = SILENCE,
) -> list[events.Event]:
    return [event for _ in range(ticks) for event in talking.tick(hearing)]


def finished_turns(emitted: list[events.Event]) -> list[tuple[str, str]]:
    return [
        (event.role, event.transcript)
        for event in emitted
        if isinstance(event, events.TurnDone)
    ]


def result(text: str, *, is_speakable: bool = True) -> events.Append:
    return events.Append(None, text, is_speakable=is_speakable)


def said(emitted: list[events.Event]) -> str:
    return "".join(
        event.text
        for event in emitted
        if isinstance(event, events.TranscriptAdded) and event.role == "assistant"
    )


class TestTimeline:
    def test_should_place_the_first_words_in_order(self) -> None:
        first, second = events.Span(0, 200), events.Span(400, 600)
        expected = [
            STARTED,
            events.TranscriptAdded("item_1", "user", " Hi", first),
            events.TurnCreated("turn_2", "user", " Hi", first),
            events.TranscriptAdded("item_3", "user", " Bo", second),
            events.TurnDelta("turn_2", " Bo", second),
        ]

        actual = run(talk(scripts.Transcribe("Hi Bo")), ticks=3)

        assert actual == expected

    def test_should_not_count_time_before_the_first_audio(self) -> None:
        actual = run(talk(), ticks=75, hearing=NO_AUDIO)

        assert actual == [STARTED, events.UsageUpdated(0)]

    def test_should_report_usage_every_fifteen_seconds(self) -> None:
        actual = run(talk(), ticks=150)

        assert actual == [
            STARTED,
            events.UsageUpdated(15_000),
            events.UsageUpdated(30_000),
        ]


class TestResults:
    def test_should_continue_the_open_turn_with_a_result_that_arrives_in_it(
        self,
    ) -> None:
        talking = talk(scripts.Say("One moment."))
        before = run(talking, ticks=6)
        talking.receive(result("Tell the user now: It is ready."))

        after = run(talking, ticks=40)

        assert finished_turns(before + after) == [
            ("assistant", " One moment. It is ready.")
        ]

    def test_should_hold_a_result_until_the_user_is_quiet(self) -> None:
        talking = talk()
        talking.receive(result("Tell the user now: It is ready."))

        during = run(talking, ticks=30, hearing=SPEECH)
        after = run(talking, ticks=30)

        assert during == [STARTED, events.Appended(None, events.Span(0, 200))]
        assert finished_turns(after) == [("assistant", " It is ready.")]

    def test_should_say_text_without_spaces_in_several_pieces(self) -> None:
        link = "https://example.com/" + "a" * 100
        talking = talk(scripts.Say(link))

        emitted = run(talking, ticks=60)

        pieces = [
            event.text for event in emitted if isinstance(event, events.TranscriptAdded)
        ]
        assert len(pieces) == 10
        assert finished_turns(emitted) == [("assistant", f" {link}")]

    def test_should_reject_a_result_for_an_unknown_request(self) -> None:
        talking = talk()
        run(talking, ticks=1)
        talking.receive(
            events.Append("item_x", "Ready.", is_speakable=True, client_event_id="mine")
        )

        actual = run(talking, ticks=30)

        assert actual == [
            events.CommandRejected(
                event_id="event_1",
                message="Unknown delegation item: 'item_x'.",
                param="delegation_item_id",
                client_event_id="mine",
            )
        ]


class TestChoiceOfResults:
    @pytest.mark.parametrize(
        ("texts", "expected"),
        [
            (["Rain at nine."], ""),
            (["Tell the user now: Rain at nine."], " Rain at nine."),
            (['For "a?". Ask the user now: Which day?'], " Which day?"),
            (["Tell the user now: Done."] * 2, " Done. Done."),
            (
                [
                    "Tell the user now: Rain at nine.",
                    "The user has not heard this yet. Tell them now: Rain at nine.",
                ],
                " Rain at nine.",
            ),
            (
                ["The user has not heard this yet. Tell them now: Rain at nine."],
                " Rain at nine.",
            ),
            (["Tell the user now: Dry.", "Wind."], " Dry."),
            (
                ['For "tell them: hi". Tell the user now: Rain at nine.'],
                " Rain at nine.",
            ),
            (["You cannot approve it. Tell the user now to look."], " look."),
            (
                ["Tell the user now in at most 3 words: A table at eight, outside."],
                " A table at",
            ),
        ],
    )
    def test_should_follow_the_wording(self, texts: list[str], expected: str) -> None:
        talking = talk()
        for text in texts:
            talking.receive(result(text))

        emitted = run(talking, ticks=120)

        assert said(emitted) == expected
        assert sum(isinstance(event, events.Appended) for event in emitted) == len(
            texts
        )

    def test_should_keep_commentary_quiet_unless_the_script_speaks_it(self) -> None:
        talking = conversation.Conversation(
            scripts.Script(
                steps=(), commentary=(scripts.Ignore(), scripts.Speak("Half done."))
            ),
            CountingIds(),
            STARTED,
        )
        for _ in range(3):
            talking.receive(result("Tell the user now: 50%.", is_speakable=False))

        assert said(run(talking, ticks=60)) == " Half done."


class TestInterruption:
    def test_should_hand_the_turn_over_in_one_moment(self) -> None:
        talking = talk(scripts.Say("one two three four five six seven eight."))
        run(talking, ticks=5)

        emitted = run(talking, ticks=10, hearing=SPEECH)

        cut, started = (
            event
            for event in emitted
            if isinstance(event, events.TurnDone | events.TurnCreated)
        )
        assert isinstance(cut, events.TurnDone)
        assert said(emitted) == " three four five"
        assert cut.transcript == " one two three four five"
        assert (cut.role, started.role) == ("assistant", "user")
        assert cut.span.end_ms - started.span.start_ms == conversation.TICK_MS

    def test_should_leave_the_user_turn_open_until_the_voice_answers(self) -> None:
        talking = talk(scripts.Transcribe("Hold on."))
        waiting = run(talking, ticks=60)
        talking.receive(result("Tell the user now: Ready."))

        answered = run(talking, ticks=20)

        assert finished_turns(waiting) == []
        assert finished_turns(answered) == [
            ("user", " Hold on."),
            ("assistant", " Ready."),
        ]

    def test_should_only_tell_the_rest_after_a_cut_off(self) -> None:
        talking = conversation.Conversation(
            scripts.Script(steps=(), results=(scripts.CutOff(after_words=2),)),
            CountingIds(),
            STARTED,
        )
        talking.receive(result("Tell the user now: A table at eight."))
        run(talking, ticks=40)
        talking.receive(
            result("Tell them only what you have not said yet: A table at eight.")
        )

        assert finished_turns(run(talking, ticks=40)) == [
            ("user", " Wait, hold on a second."),
            ("assistant", " at eight."),
        ]


class TestMissingAudio:
    def test_should_hold_everything_until_the_first_audio(self) -> None:
        talking = talk()
        talking.receive(result("Tell the user now: Ready."))

        before = run(talking, ticks=100, hearing=NO_AUDIO)
        after = run(talking, ticks=30)

        assert said(before) == ""
        assert said(after) == " Ready."

    def test_should_expire_without_any_audio(self) -> None:
        talking = talk()

        emitted = run(talking, ticks=150, hearing=NO_AUDIO)

        assert emitted[-1] == events.SessionClosed("expired", 0)
        assert talking.ending == conversation.Ending("closed", "expired")

    def test_should_stay_deaf_while_the_input_is_paused(self) -> None:
        talking = talk(scripts.WaitForSpeech(), scripts.Say("I heard you."))
        talking.receive(events.PauseInput())
        paused = run(talking, ticks=1) + run(talking, ticks=20, hearing=SPEECH)
        talking.receive(events.ResumeInput())

        resumed = run(talking, ticks=2, hearing=SPEECH)
        after = run(talking, ticks=20)

        assert paused == [STARTED, events.InputPaused()]
        assert resumed == [events.InputResumed()]
        assert said(after) == " I heard you."


class TestClosing:
    def test_should_stop_talking_at_once_and_then_close(self) -> None:
        talking = talk(scripts.Say("A long story about nothing at all."))
        run(talking, ticks=6)
        talking.receive(events.Close())

        actual = run(talking, ticks=10)

        assert actual == [events.SessionClosed("client_request", 1_800)]
        assert talking.ending == conversation.Ending("closed", "client_request")
        assert not talking.is_talking
