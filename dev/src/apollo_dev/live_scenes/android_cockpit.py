from __future__ import annotations

from typing import TYPE_CHECKING, override

from apollo_dev.device import adb_adapter
from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import cockpit, domain

if TYPE_CHECKING:
    from apollo_dev.live_scenes import stage

_CHROME = "com.android.chrome"
_CHROME_FLAGS = "chrome --disable-fre --no-default-browser-check --no-first-run"
_CHROME_FLAGS_FILE = "/data/local/tmp/chrome-command-line"
_ASSISTANT_WINDOW = "VoiceInteractionSession"
_PILOT_WINDOW = "Apollo Pilot"
_START_SECONDS = 180.0
_LONGEST_PICTURE_EDGE = 1568
_DECLINE = (165, 64)
_AGREE = (75, 64)


class AndroidCockpit(cockpit.Cockpit):
    """Pilot in Chrome on an Android device.

    Nothing here may look at the screen with `see` while Pilot is on, because that
    turns mobile control off and ends him.
    """

    command_key = "ctrl"
    device = "device"

    def __init__(self, play: stage.Stage) -> None:
        super().__init__(play)
        self._play: stage.Stage = play

    @override
    def is_on(self) -> bool:
        return self._play.control_bar() is not None

    @override
    def stop(self) -> None:
        self._play.touch_control_bar()

    @override
    def asks(self) -> bool:
        return self._question() is not None

    @override
    def answer(self, *, may_go_on: bool) -> None:
        question = self._question()
        if question is None:
            msg = "Expected the card that asks."
            raise domain.SceneFailedError(msg)
        from_right, from_bottom = _AGREE if may_go_on else _DECLINE
        self._play.touch(
            device_domain.Point(
                round(question[2] - from_right * self._scale),
                round(question[3] - from_bottom * self._scale),
            )
        )

    @override
    def _open_browser(self) -> None:
        play = self._play
        play.allow_android_control()
        play.shell(f"echo '{_CHROME_FLAGS}' > {_CHROME_FLAGS_FILE}")
        play.shell(f"am set-debug-app --persistent {_CHROME}")
        play.shell(f"am force-stop {_CHROME}")
        # Otherwise it covers the page with a question about them.
        play.shell(f"pm grant {_CHROME} android.permission.POST_NOTIFICATIONS")
        play.page.forget()
        play.shell(
            f"am start -W -a android.intent.action.VIEW -d {play.page.url} {_CHROME}"
        )

    @override
    def _start_pilot(self) -> None:
        play = self._play
        # Answers Android's question about sharing the screen, which can't be read.
        play.shell(f"appops set {adb_adapter.APP_PACKAGE} PROJECT_MEDIA allow")
        play.hold_power()
        button = play.see("Start Pilot", _START_SECONDS).center
        play.see_android_control()
        play.page.forget()
        play.touch(button)

    @override
    def _see_card_closed(self) -> None:
        self._play.wait_until(
            "that the card has closed",
            lambda: not self._play.shows_window(_ASSISTANT_WINDOW),
        )

    @override
    def _see_nothing_left(self) -> None:
        self._play.wait_until(
            "that Pilot's ink and card are gone",
            lambda: not self._play.windows_called(_PILOT_WINDOW),
        )

    @override
    def _picture_size(self) -> tuple[int, int]:
        width, height = self._screen
        longest = max(width, height)
        edges = (edge * _LONGEST_PICTURE_EDGE // longest for edge in (width, height))
        fitted_width, fitted_height = (edge // 2 * 2 for edge in edges)
        return fitted_width, fitted_height

    def _question(self) -> tuple[int, int, int, int] | None:
        """Find the card that asks the user, beside the ink that covers the screen."""
        cards = [
            frame
            for frame in self._play.windows_called(_PILOT_WINDOW)
            if self._is_part(frame[2] - frame[0], frame[3] - frame[1])
        ]
        return cards[0] if cards else None

    def _is_part(self, width: int, height: int) -> bool:
        """Tell whether that is less than the screen, whichever way it is turned."""
        return height > 0 and sorted((width, height)) != sorted(self._screen)
