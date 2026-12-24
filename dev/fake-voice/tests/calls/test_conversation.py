from __future__ import annotations

import itertools

from apollo_fake_voice.calls import conversation, events, scripts

STARTED = events.SessionStarted("rtc_1", expires_at=1_800_000_000)
SILENCE = conversation.Hearing(has_audio=True, is_speaking=False)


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
        no_audio = conversation.Hearing(has_audio=False, is_speaking=False)

        actual = run(talk(), ticks=75, hearing=no_audio)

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
        talking.receive(events.Append(None, "It is ready.", is_speakable=True))

        after = run(talking, ticks=40)

        assert finished_turns(before + after) == [
            ("assistant", " One moment. It is ready.")
        ]

    def test_should_hold_a_result_until_the_user_is_quiet(self) -> None:
        user_speaks = conversation.Hearing(has_audio=True, is_speaking=True)
        talking = talk()
        talking.receive(events.Append(None, "It is ready.", is_speakable=True))

        during = run(talking, ticks=30, hearing=user_speaks)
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


class TestClosing:
    def test_should_stop_talking_at_once_and_then_close(self) -> None:
        talking = talk(scripts.Say("A long story about nothing at all."))
        run(talking, ticks=6)
        talking.receive(events.Close())

        actual = run(talking, ticks=10)

        assert actual == [events.SessionClosed("client_request", 1_800)]
        assert talking.ending == conversation.Ending("closed", "client_request")
        assert not talking.is_talking
