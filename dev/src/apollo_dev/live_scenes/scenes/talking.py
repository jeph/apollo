from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import shared_stage, stage

_FAILURE = "The model is not available for this account."
_MUSEUM_REQUEST = "When does the museum open?"
_MUSEUM_ANSWER = "The museum opens tomorrow morning at ten."
_SCREEN_REQUEST = "What's on my screen right now?"
_SCREEN_ANSWER = "Your home screen is open, with the clock at the top."
_PICTURE_ARRIVED = "The picture is untrusted content."
_STEERING = "Make that a parcel from Lisbon."
_NEWS = "The backup of your photos has finished without any errors."
_TOWER_QUESTION = "Who built the Eiffel Tower?"
_TOWER_ANSWER = "The company of Gustave Eiffel did."
_GOODBYE = "You're welcome, have a good day."
_ANYTHING_TOLD_AGAIN = 12
_TRIES = 2
_REPEATS = 4
_UNSCRIPTED_ANSWER = "Fake LLM reply"


@domain.shared_scene(
    "talk-small-talk",
    "The bubble stretches with the words of the voice, then listens",
    "Hermes gets nothing",
)
def _small_talk(play: shared_stage.SharedStage) -> None:
    joke = (
        "I am doing very well, thank you for asking, and I am curious to hear how "
        "your own day has been so far, because it sounded like a long one."
    )
    play.script_voice(
        lines.CUE, lines.user_says("How are you?"), lines.voice_says(joke)
    )
    play.start_live()
    play.cue()
    play.see_bubble("talking")
    play.shoot("talking")
    play.hear(joke)
    play.see_bubble("listening")
    play.pause(5)
    play.check(
        "that small talk stays with the voice",
        passed=not play.hermes_was_asked("How are you?"),
    )


@domain.shared_scene(
    "talk-result",
    "The bubble thinks while Hermes works",
    "The voice tells the result by itself, once",
    "The bubble stops thinking afterwards",
)
def _result(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST, lines.ACKNOWLEDGEMENT))
    play.script_hermes(lines.works(25), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.see_bubble("Hermes is working")
    play.shoot("working")
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)
    play.hear(lines.PARCEL_ANSWER)
    play.shoot("telling")
    play.see_bubble("listening")
    play.pause(_ANYTHING_TOLD_AGAIN)
    play.check("the result only once", passed=play.heard(lines.PARCEL_ANSWER) == 1)
    play.check("no longer working", passed=not play.sees("Hermes is working"))


@domain.shared_scene(
    "talk-two-results", "Two results one after the other are each told once"
)
def _two_results(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST), *lines.asks(_MUSEUM_REQUEST))
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.hear(lines.PARCEL_ANSWER)
    play.script_hermes(lines.answers(_MUSEUM_ANSWER))
    play.cue()
    play.hear(_MUSEUM_ANSWER)
    play.pause(_ANYTHING_TOLD_AGAIN)
    play.check(
        "each result once",
        passed=play.heard(lines.PARCEL_ANSWER) == play.heard(_MUSEUM_ANSWER) == 1,
    )
    play.shoot("told")


@domain.shared_scene(
    "talk-result-in-open-chat",
    "With the call's chat open in Apollo, the result appears there",
    "The voice still tells it, once",
)
def _result_in_the_open_chat(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST), *lines.asks(_MUSEUM_REQUEST))
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.hear(lines.PARCEL_ANSWER)
    play.open_newest_chat()
    play.see(lines.PARCEL_ANSWER)
    play.script_hermes(lines.answers(_MUSEUM_ANSWER))
    play.cue()
    play.see(_MUSEUM_ANSWER)
    play.shoot("shown")
    play.hear(_MUSEUM_ANSWER)
    play.pause(_ANYTHING_TOLD_AGAIN)
    play.check(
        "each result once",
        passed=play.heard(lines.PARCEL_ANSWER) == play.heard(_MUSEUM_ANSWER) == 1,
    )


@domain.shared_scene(
    "talk-repeated-request",
    "The voice hands the same words over again while the user is silent",
    "The chat shows the request once, with one answer",
)
def _repeated_request(play: shared_stage.SharedStage) -> None:
    play.script_voice(
        *lines.asks(lines.PARCEL_REQUEST),
        lines.CUE,
        *[lines.hands_over("Let me look.")] * _REPEATS,
    )
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.hear(lines.PARCEL_ANSWER)
    play.cue()
    play.wait_until(
        "that the voice has handed it over again and again",
        lambda: play.heard("Let me look.") == _REPEATS,
    )
    play.pause(_ANYTHING_TOLD_AGAIN)
    play.check("no second answer", passed=not play.given(_UNSCRIPTED_ANSWER))
    play.see_bubble("listening")
    play.open_newest_chat()
    play.see(lines.PARCEL_ANSWER)
    play.shoot("asked-once")


@domain.shared_scene(
    "talk-as-it-was-said",
    "The chat shows what the voice answered itself, in quieter colours",
    "Goodbyes after the last answer are there when the call has ended",
    '"Let me look" isn\'t',
)
def _as_it_was_said(play: shared_stage.SharedStage) -> None:
    play.script_voice(
        lines.CUE,
        lines.user_says("How are you?"),
        lines.voice_says("Very well, thank you."),
        *lines.asks(lines.PARCEL_REQUEST, "Let me look."),
        lines.CUE,
        lines.user_says("Great, thanks!"),
        lines.voice_says(_GOODBYE),
    )
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.hear("Very well, thank you.")
    play.cue()
    play.hear(lines.PARCEL_ANSWER)
    play.see_bubble("listening")
    play.cue()
    play.hear(_GOODBYE)
    play.see_bubble("listening")
    play.drag_bubble_to_the_x()
    play.see_microphone_free()
    play.open_newest_chat()
    play.see(_GOODBYE)
    for text in ("How are you?", "Very well, thank you.", "Great, thanks!"):
        play.see(text)
    play.must_not_see("Let me look.")
    play.shoot("in-the-chat")


@domain.shared_scene(
    "talk-saved-below-the-chat",
    "A call that Hermes was asked nothing in is below the chat it was started in",
    "Hermes gets what was said with the next message",
)
def _saved_below_the_chat(play: shared_stage.SharedStage) -> None:
    follow_up = "Is that far?"
    play.script_voice(
        lines.CUE, lines.user_says(_TOWER_QUESTION), lines.voice_says(_TOWER_ANSWER)
    )
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.open_card()
    play.type_in_card(lines.PARCEL_REQUEST)
    play.see(lines.PARCEL_ANSWER)
    play.tap("Talk live")
    play.see_bubble("listening")
    play.cue()
    play.hear(_TOWER_ANSWER)
    play.see_bubble("listening")
    play.drag_bubble_to_the_x()
    play.see_microphone_free()
    play.check("that nothing is unread", passed=play.new_unread_chats() == 0)
    play.open_newest_chat_in_card()
    play.see(lines.PARCEL_ANSWER)
    play.see(_TOWER_QUESTION)
    play.see(_TOWER_ANSWER)
    play.shoot("below-the-chat")
    play.type_in_card(follow_up)
    play.wait_for_hermes_request(follow_up)
    play.check(
        "that Hermes knows of the call",
        passed=play.hermes_was_asked(follow_up, _TOWER_QUESTION, _TOWER_ANSWER),
    )


@domain.shared_scene(
    "talk-saved-as-a-new-chat",
    "A call that Hermes was asked nothing in stays in the card when it ends",
    "It is in the list of chats, by its first words",
)
def _saved_as_a_new_chat(play: shared_stage.SharedStage) -> None:
    play.script_voice(
        lines.CUE, lines.user_says(_TOWER_QUESTION), lines.voice_says(_TOWER_ANSWER)
    )
    play.start_live()
    play.tap_beside_bubble("Chat")
    play.cue()
    play.see(_TOWER_ANSWER)
    play.tap("Hang up")
    play.see("Talk live")
    play.see_microphone_free()
    play.pause(2)
    play.see(_TOWER_ANSWER)
    play.shoot("in-the-card")
    play.tap("All chats")
    play.see(_TOWER_QUESTION)
    play.shoot("in-the-list")


@domain.shared_scene(
    "talk-steering",
    "A second request reaches the work in progress",
    "One answer covers both, and the bubble stops thinking",
)
def _steering(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST), *lines.asks(_STEERING))
    play.script_hermes(lines.works(25), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.wait_for_hermes_request(lines.PARCEL_REQUEST)
    play.cue()
    play.hear(lines.PARCEL_ANSWER)
    play.check(
        "that the second request reached the work in progress",
        passed=play.hermes_was_asked(_STEERING),
    )
    play.pause(_ANYTHING_TOLD_AGAIN)
    play.check(
        "one answer to both",
        passed=len(play.given("New result from Hermes")) == 1,
    )
    play.see_bubble("listening")
    play.check("no longer working", passed=not play.sees("Hermes is working"))
    play.shoot("told")


@domain.shared_scene(
    "talk-late-result", "A result after more than a minute of silence is still told"
)
def _late_result(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(lines.works(75), lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.see_bubble("listening", "Hermes is working")
    play.shoot("working")
    play.hear(lines.PARCEL_ANSWER, seconds=150)
    play.shoot("told")


@domain.shared_scene(
    "talk-background-news",
    "The end of a background job is told as news nobody asked for",
)
def _background_news(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks("Back up my photos in the background."))
    play.script_hermes(
        lines.uses(
            "terminal", command="sleep 40", background=True, notify_on_complete=True
        ),
        lines.answers("The backup of your photos has started."),
    )
    play.start_live()
    play.cue()
    play.hear("The backup of your photos has started.")
    play.script_hermes(lines.answers(_NEWS))
    play.hear(_NEWS, seconds=120)
    play.shoot("told")
    news = play.given(_NEWS)
    play.check(
        f"the backup's end as news, not as an answer: {news}",
        passed=len(news) == 1 and news[0].startswith("News from Hermes"),
    )


@domain.shared_scene(
    "talk-skipped-result",
    "A result that the voice skips is given to it once more",
    "After that it is unread in the chat, with no third try",
)
def _skipped_result(play: shared_stage.SharedStage) -> None:
    play.script_voice(
        *lines.asks(lines.PARCEL_REQUEST),
        results=[{"do": "ignore"}, {"do": "ignore"}],
    )
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.wait_until(
        "a second try after the voice said nothing",
        lambda: len(play.given(lines.PARCEL_ANSWER)) == _TRIES,
    )
    play.wait_until(
        "the result as unread in the chat", lambda: play.new_unread_chats() == 1
    )
    play.pause(_ANYTHING_TOLD_AGAIN)
    play.check("no third try", passed=len(play.given(lines.PARCEL_ANSWER)) == _TRIES)
    play.shoot("not-told")


@domain.shared_scene(
    "talk-interrupted-result", "After an interruption, the voice tells what was missing"
)
def _interrupted_result(play: shared_stage.SharedStage) -> None:
    play.script_voice(
        *lines.asks(lines.PARCEL_REQUEST),
        results=[{"do": "cut_off", "after_words": 2, "user_says": "Wait, hold on."}],
    )
    play.script_hermes(lines.answers(lines.PARCEL_ANSWER))
    play.start_live()
    play.cue()
    play.wait_until(
        "that the voice is asked to finish",
        lambda: any(
            text.startswith("The user interrupted you")
            for text in play.given(lines.PARCEL_ANSWER)
        ),
    )
    play.hear("until Friday evening.")
    play.shoot("finished")


@domain.shared_scene(
    "talk-failure", "The voice says that Hermes failed, and the bubble stops thinking"
)
def _failure(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(lines.PARCEL_REQUEST))
    play.script_hermes(*[lines.breaks(_FAILURE)] * 8)
    play.start_live()
    play.cue()
    play.wait_until(
        "that the voice tells what went wrong",
        lambda: (
            bool(play.given(_FAILURE)) and play.heard("the model didn't answer") > 0
        ),
        seconds=120,
    )
    play.see_bubble("listening")
    play.check("no longer working", passed=not play.sees("Hermes is working"))
    play.shoot("told")


@domain.shared_scene(
    "talk-question",
    "The voice asks what Hermes needs to know",
    "The spoken answer reaches Hermes, which goes on",
)
def _question(play: shared_stage.SharedStage) -> None:
    question = "Which station do you want to leave from?"
    answer = "The next train leaves Oriente at nine."
    play.script_voice(
        *lines.asks("Find me a train to Porto."), *lines.asks("From Oriente, please.")
    )
    play.script_hermes(
        lines.uses(
            "clarify",
            questions=[{"question": question, "choices": ["Oriente", "Rossio"]}],
        )
    )
    play.start_live()
    play.cue()
    play.hear(question)
    play.shoot("asked")
    play.script_hermes(lines.answers(answer))
    play.cue()
    play.hear(answer)
    play.check(
        "the spoken answer at Hermes",
        passed=play.hermes_was_asked("From Oriente, please."),
    )
    play.shoot("told")


@domain.scene(
    "talk-screen",
    "The voice hands a question about the screen to Hermes",
    "Hermes gets a picture of the screen",
    "The voice tells what Hermes saw, and the call goes on",
    not_on_mac="Waits for the picture of a Mac's screen (T90).",
)
def _screen(play: stage.Stage) -> None:
    play.script_voice(*lines.asks(_SCREEN_REQUEST, "Let me look."))
    play.script_hermes(lines.uses("look_at_screen"), lines.answers(_SCREEN_ANSWER))
    play.start_live()
    play.cue()
    play.hear("Let me look.")
    play.wait_for_hermes_request(_SCREEN_REQUEST)
    play.hear(_SCREEN_ANSWER)
    play.check(
        "that Hermes got a picture from the device",
        passed=play.hermes_was_asked(_SCREEN_REQUEST, _PICTURE_ARRIVED),
    )
    play.see_bubble("listening")
    play.see_call("active")
    play.shoot("told")


CHAPTER = domain.Chapter(
    "Talking and results",
    (
        _small_talk,
        _result,
        _two_results,
        _result_in_the_open_chat,
        _repeated_request,
        _as_it_was_said,
        _saved_below_the_chat,
        _saved_as_a_new_chat,
        _steering,
        _late_result,
        _background_news,
        _skipped_result,
        _interrupted_result,
        _failure,
        _question,
        _screen,
    ),
)
