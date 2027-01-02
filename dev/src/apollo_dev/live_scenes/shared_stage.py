from __future__ import annotations

import abc
import dataclasses
import re
from typing import TYPE_CHECKING

from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import call_log, domain
from apollo_dev.voice import domain as voice_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

    from apollo_dev.live_scenes import app_preferences, cockpit, practice_page
    from apollo_dev.llm import domain as llm_domain
    from apollo_dev.skydive import domain as skydive_domain

BUBBLE = "Apollo Live"
# A Mac doesn't tell assistive technology the hint in an empty text field.
BESIDE_FIELD = "Attach photos or files"
WAIT_SECONDS = 60.0
BRIEF_SECONDS = 1.0

_CHAT_TITLE = "Fake LLM"


@dataclasses.dataclass(frozen=True)
class Ports:
    voice: voice_domain.FakeVoiceClient
    skydive: skydive_domain.FakeSkydiveClient
    page: practice_page.PracticePage
    llm: llm_domain.FakeLlmClient
    hermes: domain.Hermes
    clock: device_domain.Clock


class SharedStage(abc.ABC):
    """What a scene can do and see on every platform."""

    def __init__(self, ports: Ports, name: str, folder: pathlib.Path) -> None:
        self._voice = ports.voice
        self.skydive = ports.skydive
        self.page = ports.page
        self._llm = ports.llm
        self._hermes = ports.hermes
        self._clock = ports.clock
        self._name = name
        self._folder = folder
        self._old_news: frozenset[str] = frozenset()
        self.pictures: list[str] = []

    @abc.abstractmethod
    def prepare(
        self, preferences: Mapping[str, app_preferences.Value] | None = None
    ) -> None:
        """Start the app afresh with these [preferences] on top of the usual ones."""

    @abc.abstractmethod
    def tidy_up(self) -> None:
        """Undo what would outlast a scene."""

    @abc.abstractmethod
    def set_preference(self, name: str, *, value: app_preferences.Value) -> None: ...

    @abc.abstractmethod
    def open_apollo(self) -> None: ...

    @abc.abstractmethod
    def kill_apollo(self) -> None: ...

    @abc.abstractmethod
    def restart_apollo(self) -> None: ...

    @abc.abstractmethod
    def call_assistant(self) -> None:
        """Hold the power button, or press the shortcut on a computer."""

    @abc.abstractmethod
    def go_home(self) -> None:
        """Leave the app in front, or close Apollo's own window on a computer."""

    @abc.abstractmethod
    def set_offline(self, *, is_offline: bool) -> None: ...

    @abc.abstractmethod
    def set_introduced(self, *, value: bool) -> None: ...

    @abc.abstractmethod
    def forbid_microphone(self) -> None:
        """Let the system ask again whether Apollo may use the microphone."""

    @abc.abstractmethod
    def allow_microphone_when_asked(self, picture: str) -> None: ...

    @abc.abstractmethod
    def pilot(self) -> cockpit.Cockpit: ...

    @abc.abstractmethod
    def screen_size(self) -> tuple[int, int]: ...

    def open_card(self) -> None:
        self.call_assistant()
        self.see("Talk live")

    @abc.abstractmethod
    def type_in_card(self, text: str) -> None: ...

    @abc.abstractmethod
    def touch(self, point: device_domain.Point) -> None: ...

    @abc.abstractmethod
    def drag_to(
        self, bubble: device_domain.Element, target: device_domain.Point
    ) -> None: ...

    @abc.abstractmethod
    def drag_to_the_x(self, bubble: device_domain.Element) -> None: ...

    @abc.abstractmethod
    def see_microphone_free(self) -> None: ...

    @abc.abstractmethod
    def _windows(self) -> tuple[device_domain.Element, ...]: ...

    @abc.abstractmethod
    def _save_picture(self, path: pathlib.Path) -> None: ...

    @abc.abstractmethod
    def _news(self) -> frozenset[str]:
        """Name the chats with news, as the bubble sees them."""

    def open_newest_chat(self) -> None:
        self.open_apollo()
        self._tap_newest_chat()

    def pause(self, seconds: float) -> None:
        self._clock.sleep(seconds)

    def open_newest_chat_in_card(self) -> None:
        self.open_card()
        self.tap("All chats")
        self._tap_newest_chat()

    def tap_beside(self, landmark: str, label: str) -> None:
        """Tap the button with this label that is level with another text."""
        level = self.see(landmark).center.y
        buttons = self._see_all(label)
        self.touch(min(buttons, key=lambda it: abs(it.center.y - level)).center)

    def tap(self, label: str) -> None:
        self.touch(self.see(label).center)

    def start_live(self) -> None:
        self.open_card()
        self.tap("Talk live")
        self.see_bubble("listening")

    def end_call(self) -> None:
        self._voice.reset()
        self.see_no_bubble()

    def tap_bubble(self) -> None:
        self.touch(self.see(BUBBLE).center)

    def tap_beside_bubble(self, label: str) -> None:
        """Tap a button that a tap on the bubble brings up."""
        self.tap_bubble()
        self.tap(label)

    def drag_bubble_to_the_x(self) -> None:
        self.drag_to_the_x(self.see(BUBBLE))

    def drag_bubble(self, target: device_domain.Point) -> None:
        self.drag_to(self.see(BUBBLE), target)

    def script_voice(self, *steps: Mapping[str, object], **more: object) -> None:
        idle = {"do": "wait", "seconds": 600}
        self._voice.queue_scripts(({"steps": [*steps, idle], **more},))

    def refuse_calls(self, refused_as: str) -> None:
        self._voice.queue_scripts(({"refuse": {"as": refused_as}},))

    def use_up_voice(self, resets_at: int) -> None:
        self._voice.set_allowance(voice_domain.Allowance(100, resets_at))

    def cue(self) -> None:
        self._voice.cue()

    def script_hermes(self, *replies: llm_domain.ScriptedReply) -> None:
        self._llm.queue_replies(replies)

    def see(self, label: str, seconds: float = WAIT_SECONDS) -> device_domain.Element:
        return self._see_all(label, seconds)[0]

    def sees(self, label: str) -> bool:
        return bool(self._read(label))

    def must_not_see(self, label: str) -> None:
        self.check(f"no {label!r} on the screen", passed=not self.sees(label))

    def see_bubble(self, *looks: str, seconds: float = WAIT_SECONDS) -> None:
        def has_look() -> bool:
            return any(
                all(look in label for look in (BUBBLE, *looks))
                for element in self._windows()
                for label in element.labels
            )

        self.wait_until(f"the bubble as {', '.join(looks)}", has_look, seconds)

    def see_no_bubble(self) -> None:
        self.wait_until("that the Live bubble is gone", lambda: not self._read(BUBBLE))

    def see_closed_bubble(self, name: str) -> device_domain.Element:
        """Wait for the bubble without a call, whose name is a pattern."""
        self.wait_until(
            f"the bubble called {name!r}", lambda: bool(self._closed_bubble(name))
        )
        self.pause(BRIEF_SECONDS)
        return self._closed_bubble(name)[0]

    def see_no_closed_bubble(self, name: str) -> None:
        self.pause(2 * BRIEF_SECONDS)
        self.check(f"no bubble called {name!r}", passed=not self._closed_bubble(name))

    def see_call(self, state: str) -> voice_domain.VoiceCall:
        self.wait_until(f"a call that is {state}", lambda: self._call_is(state))
        return self.call()

    def call(self) -> voice_domain.VoiceCall:
        return voice_domain.choose_call(self._voice.calls())

    def voice_instructions(self) -> str:
        return str(self.call().session.get("instructions"))

    def calls(self) -> int:
        return len(self._voice.calls())

    def hear(self, words: str, seconds: float = WAIT_SECONDS) -> None:
        self.wait_until(
            f"that the voice says {words!r}",
            lambda: any(words in text for text in call_log.told(self.call())),
            seconds,
        )

    def heard(self, words: str) -> int:
        return sum(text.count(words) for text in call_log.told(self.call()))

    def given(self, words: str) -> tuple[str, ...]:
        """Return the messages with these words that the app gave the voice to say."""
        texts = call_log.given(self.call(), "speakable")
        return tuple(text for text in texts if words in text)

    def wait_for_note(self, words: str) -> None:
        """Wait until the app has told the voice something it only has to know."""
        self.wait_until(
            f"that the voice learns {words!r}",
            lambda: any(
                words in text for text in call_log.given(self.call(), "commentary")
            ),
        )

    def hermes_was_asked(self, *words: str) -> bool:
        """Tell whether one request to the model has all these words."""
        requests = [
            "\n".join(message.content for message in request.messages)
            for request in self._llm.recorded_requests()
        ]
        return any(all(part in request for part in words) for request in requests)

    def wait_for_hermes_request(self, words: str) -> None:
        self.wait_until(
            f"that Hermes gets {words!r}", lambda: self.hermes_was_asked(words)
        )

    def new_unread_chats(self) -> int:
        """Count chats that only now have news, as the bubble sees them."""
        return len(self._news() - self._old_news)

    def shoot(self, what: str) -> None:
        self.take_picture(what)

    def take_picture(self, what: str) -> pathlib.Path:
        path = self._next_picture(what)
        self._save_picture(path)
        return path

    def keep_picture(self, what: str, png: bytes) -> pathlib.Path:
        """Put a picture that somebody else took beside the others."""
        path = self._next_picture(what)
        path.write_bytes(png)
        return path

    def _next_picture(self, what: str) -> pathlib.Path:
        path = self._folder / f"{self._name}-{len(self.pictures) + 1}-{what}.png"
        self.pictures.append(path.name)
        return path

    def check(self, what: str, *, passed: bool) -> None:
        if not passed:
            msg = f"Expected {what}."
            raise domain.SceneFailedError(msg)

    def wait_until(
        self,
        what: str,
        condition: Callable[[], bool],
        seconds: float = WAIT_SECONDS,
    ) -> None:
        deadline = self._clock.now() + seconds
        while not condition():
            if self._clock.now() >= deadline:
                msg = f"Waited {seconds:.0f} s for {what}."
                raise domain.SceneFailedError(msg)
            self._clock.sleep(BRIEF_SECONDS / 4)

    def describe_screen(self) -> str:
        return device_domain.describe(self._windows())

    def describe_call(self) -> list[str]:
        call = self.call()
        return [
            f"The call is {call.state}, ended by {call.ended_by}.",
            *(f"told: {text}" for text in call_log.told(call)),
            *(f"given: {text}" for text in call_log.given(call, "speakable")),
        ]

    def describe_page(self) -> list[str]:
        lines = [str(report) for report in self.page.reports()]
        for session in self.skydive.sessions():
            lines.append(f"The Pilot session is {session.state} ({session.ended_by}).")
            lines += map(str, (*session.commands, *session.tools))
        return lines

    def _tap_newest_chat(self) -> None:
        self.touch(min(self._see_all(_CHAT_TITLE), key=_height).center)

    def _see_all(
        self, label: str, seconds: float = WAIT_SECONDS
    ) -> tuple[device_domain.Element, ...]:
        """Wait until a label stands still, because cards slide in."""
        reads: list[tuple[device_domain.Element, ...]] = [()]

        def is_steady() -> bool:
            reads.append(self._read(label))
            return bool(reads[-1]) and reads[-1] == reads[-2]

        self.wait_until(f"{label!r} on the screen", is_steady, seconds)
        return reads[-1]

    def _closed_bubble(self, name: str) -> tuple[device_domain.Element, ...]:
        return tuple(
            item
            for item in self._windows()
            if any(re.fullmatch(name, label) for label in item.labels)
        )

    def _read(self, label: str) -> tuple[device_domain.Element, ...]:
        return device_domain.find_by_label(self._windows(), label)

    def _call_is(self, state: str) -> bool:
        return bool(self._voice.calls()) and self.call().state == state


def _height(element: device_domain.Element) -> int:
    return element.center.y
