from __future__ import annotations

from typing import TYPE_CHECKING

from apollo_dev.live_scenes import domain, lines

if TYPE_CHECKING:
    from apollo_dev.live_scenes import shared_stage

_REQUEST = "Clean up the temporary folder."
_ANSWER = "The temporary folder is clean again, and nothing else was touched."
_ALLOW = "Allow Once"
_DENY = "Deny"


@domain.shared_scene(
    "approve-by-tap",
    "The buttons are on the screen while the call goes on",
    "Hermes waits for the tap, and then its result is told",
)
def _by_tapping(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(_REQUEST))
    play.script_hermes(*lines.deletes("apollo-t20"), lines.answers(_ANSWER))
    play.start_live()
    play.cue()
    play.see(_ALLOW)
    play.shoot("asked")
    play.check("that the call goes on", passed=play.call().state == "active")
    play.check("no result yet", passed=not play.given(_ANSWER))
    play.tap(_ALLOW)
    play.hear(_ANSWER)
    play.must_not_see(_ALLOW)
    play.shoot("told")


@domain.shared_scene(
    "approve-by-voice", "Saying yes approves nothing, and the buttons stay"
)
def _by_saying_yes(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(_REQUEST), *lines.asks("Yes, go ahead."))
    play.script_hermes(*lines.deletes("apollo-t20"), lines.answers(_ANSWER))
    play.start_live()
    play.cue()
    play.see(_ALLOW)
    play.cue()
    play.pause(10)
    play.see(_ALLOW)
    play.shoot("still-asked")
    play.check("no result yet", passed=not play.given(_ANSWER))
    play.tap(_DENY)
    play.see_bubble("listening")
    play.must_not_see(_ALLOW)


@domain.shared_scene(
    "approve-twice", "Two approvals after each other each get their own buttons"
)
def _twice(play: shared_stage.SharedStage) -> None:
    play.script_voice(*lines.asks(_REQUEST))
    play.script_hermes(
        *lines.deletes("apollo-t20-first"),
        *lines.deletes("apollo-t20-second"),
        lines.answers(_ANSWER),
    )
    play.start_live()
    play.cue()
    play.see("apollo-t20-first")
    play.shoot("first")
    play.tap(_ALLOW)
    play.see("apollo-t20-second")
    play.shoot("second")
    play.tap(_ALLOW)
    play.hear(_ANSWER)
    play.must_not_see(_ALLOW)


CHAPTER = domain.Chapter("Approvals", (_by_tapping, _by_saying_yes, _twice))
