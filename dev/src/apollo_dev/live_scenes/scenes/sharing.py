from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_SEES = "sees your screen"
_NOTE = "A page with the train times to Porto."
_QUESTION = "When does the next train leave?"
_ANSWER = "The next train to Porto leaves at nine."
_STARTED = "The user now shares their screen with you."
_DECLINED = "The user didn't share their screen"
_CHANGED = "The user's screen has just changed."
_HIDDEN = "the app on it doesn't let itself be shown"
_ENDED = "The user no longer shares their screen"


def _with_the_button(play: stage.Stage) -> None:
    play.script_voice(*lines.asks(_QUESTION, "Let me look."))
    play.show_note(_NOTE)
    play.open_card()
    play.tap("Share screen")
    play.see("Share one app")
    play.shoot("prompt")
    play.accept_sharing()
    play.see_bubble(_SEES)
    play.shoot("sharing")
    play.wait_for_note(_STARTED)
    play.wait_for_note(_NOTE)
    play.show_answer(_ANSWER)
    play.cue()
    play.hear(_ANSWER)
    play.check(
        "that the question stays away from Hermes",
        passed=not play.hermes_was_asked(_QUESTION),
    )
    play.show_note("The settings of the phone.")
    play.open_settings()
    play.wait_for_note(_CHANGED)
    play.wait_for_note("The settings of the phone.")


def _start_sharing(play: stage.Stage) -> None:
    play.show_note(_NOTE)
    play.start_live()
    play.tap_sharing_button()
    play.accept_sharing()
    play.see_bubble(_SEES)
    play.wait_for_note(_NOTE)


def _asked_by_the_voice(play: stage.Stage) -> None:
    play.script_voice(
        lines.CUE,
        lines.user_says("What is on my screen?"),
        lines.voice_says("Can you show me?"),
    )
    # The home screen can move once while the question is answered.
    play.show_note(_NOTE)
    play.show_note(_NOTE)
    play.start_live()
    play.cue()
    play.accept_sharing()
    play.see_bubble(_SEES)
    play.shoot("sharing")
    play.wait_for_note(_NOTE)


def _declined(play: stage.Stage) -> None:
    play.start_live()
    play.tap_sharing_button()
    play.tap("Cancel")
    play.wait_for_note(_DECLINED)
    play.see_bubble("listening")
    play.must_not_see(_SEES)
    play.shoot("declined")
    play.see_call("active")


def _see_it_ended(play: stage.Stage) -> None:
    play.wait_for_note(_ENDED)
    play.wait_until(
        "that Android no longer captures the screen",
        lambda: not play.is_screen_captured(),
    )
    play.see_call("active")


def _stopped_by_button(play: stage.Stage) -> None:
    _start_sharing(play)
    play.tap_sharing_button()
    _see_it_ended(play)
    play.see_bubble("listening")
    play.must_not_see(_SEES)
    play.shoot("stopped")


def _stopped_by_voice(play: stage.Stage) -> None:
    play.script_voice(
        lines.CUE,
        lines.user_says("You can stop looking at my screen."),
        lines.voice_says("I'll stop looking."),
    )
    _start_sharing(play)
    play.cue()
    _see_it_ended(play)


def _locked(play: stage.Stage) -> None:
    _start_sharing(play)
    play.lock()
    _see_it_ended(play)
    play.unlock()
    play.see_bubble("listening")
    play.must_not_see(_SEES)
    play.shoot("unlocked")


def _hung_up(play: stage.Stage) -> None:
    _start_sharing(play)
    play.drag_bubble_to_the_x()
    play.see_no_bubble()
    play.wait_until(
        "that Android no longer captures the screen",
        lambda: not play.is_screen_captured(),
    )
    play.see_microphone_free()
    play.shoot("over")


def _secret_app(play: stage.Stage) -> None:
    _start_sharing(play)
    play.shell("am start -W -a android.app.action.SET_NEW_PASSWORD")
    play.tap("PIN")
    play.wait_for_note(_HIDDEN)
    play.shoot("secret")
    play.see_call("active")


def _for_hermes(play: stage.Stage) -> None:
    play.script_voice(*lines.asks("Book that train for me.", "Let me look."))
    play.script_hermes(lines.answers("The train is booked for nine."))
    _start_sharing(play)
    play.show_answer(None)
    play.cue()
    play.hear("The train is booked for nine.")
    play.check(
        "the request at Hermes",
        passed=play.hermes_was_asked("Book that train for me."),
    )


def _used_up(play: stage.Stage) -> None:
    _start_sharing(play)
    play.refuse_note("used_up")
    play.open_settings()
    _see_it_ended(play)
    play.shoot("ended")


CHAPTER = domain.Chapter(
    "Sharing the screen",
    (
        domain.Scene(
            "share-by-button",
            (
                (
                    "Share screen on the card brings up Android's question, and then "
                    "Live and sharing start together"
                ),
                "The bubble shows that the voice sees the screen",
                "The voice gets a note of the screen, and another when it changes",
                "A question about the screen is answered without Hermes",
            ),
            _with_the_button,
        ),
        domain.Scene(
            "share-by-voice",
            ("When the voice asks to see the screen, Android asks the user",),
            _asked_by_the_voice,
        ),
        domain.Scene(
            "share-for-hermes",
            ("What the picture can't answer goes to Hermes",),
            _for_hermes,
        ),
        domain.Scene(
            "share-declined",
            ("The call goes on without the screen, and the voice knows",),
            _declined,
        ),
        domain.Scene(
            "share-stop-button",
            ("Stop sharing beside the bubble ends the sharing, not the call",),
            _stopped_by_button,
        ),
        domain.Scene(
            "share-stop-voice",
            ("The voice can end the sharing when the user says so",),
            _stopped_by_voice,
        ),
        domain.OpenScene(
            "share-stop-android",
            ("Stopping in Android's own notice ends the sharing, not the call",),
            "By hand: Android shows its notice differently in each version",
        ),
        domain.Scene(
            "share-locked",
            ("Locking the phone ends the sharing, not the call",),
            _locked,
        ),
        domain.Scene(
            "share-hang-up",
            ("Hanging up ends the sharing too",),
            _hung_up,
        ),
        domain.Scene(
            "share-secret-app",
            ("The voice knows when an app doesn't let itself be shown",),
            _secret_app,
        ),
        domain.Scene(
            "share-used-up",
            ("Sharing ends when the plan can't read the screen any more",),
            _used_up,
        ),
    ),
)
