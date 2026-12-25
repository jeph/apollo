from __future__ import annotations

import dataclasses
import shlex
from typing import TYPE_CHECKING

from apollo_dev.device import adb_adapter
from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import app_preferences, call_log, domain
from apollo_dev.voice import domain as voice_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

    from apollo_dev.llm import domain as llm_domain

APP = adb_adapter.APP_PACKAGE
BUBBLE = "Apollo Live"
CALLER = "5551234"
PIN = "1234"
WAIT_SECONDS = 60.0
BRIEF_SECONDS = 1.0

_ACTIVITY = f"{APP}/io.jeph.apollo.MainActivity"
_ACCESSIBILITY = f"{APP}/io.jeph.apollo.control.ApolloAccessibilityService"
_ASSISTANT_ROLE = "android.app.role.ASSISTANT"
_KEY_ASSISTANT = 219
_KEY_WAKE = 224
_KEY_SLEEP = 223
_KEY_BACK = 4
_KEY_HOME = 3
_KEY_ANSWER = 5
_KEY_ENTER = 66
_CHAT_TITLE = "Fake LLM reply"
_SHARING_BUTTON = "Apollo Live screen sharing"
_LEFT_BUTTON = 1
_NO_BUTTON = 0
_DRAG_STEPS = 12
_X_HEIGHT = 0.907
_STEADY_READS = 2


@dataclasses.dataclass(frozen=True)
class Ports:
    phone: domain.ScenePhone
    voice: voice_domain.VoiceController
    llm: llm_domain.LlmController
    hermes: domain.Hermes
    clock: device_domain.Clock


class Stage:
    """Everything a scene can do to the phone, the fake voice and Hermes, and see."""

    def __init__(
        self, serial: str, ports: Ports, name: str, folder: pathlib.Path
    ) -> None:
        self._serial = serial
        self._phone = ports.phone
        self._voice = ports.voice
        self._llm = ports.llm
        self._hermes = ports.hermes
        self._clock = ports.clock
        self._name = name
        self._folder = folder
        self._tool_calls = 0
        self._old_news: frozenset[str] = frozenset()
        self.pictures: list[str] = []

    def tidy_up(self) -> None:
        """Undo what would outlast a scene: a phone call, no network, a PIN, a call."""
        self.end_phone_call()
        self.set_offline(is_offline=False)
        self.shell(f"locksettings clear --old {PIN} || true")
        self._voice.reset()

    def prepare(self) -> None:
        self.tidy_up()
        self.shell("settings put system accelerometer_rotation 0")
        self.shell("settings put system user_rotation 0")
        self.shell("settings put system screen_off_timeout 1800000")
        self.shell("settings put global hide_error_dialogs 1")
        # The keyboard would explain handwriting, as console touches look like a pen.
        self.shell("settings put secure stylus_handwriting_enabled 0")
        self.shell("settings delete secure enabled_accessibility_services")
        self.wake()
        # Android restarts its assistant at once, which would write old settings back.
        self.shell(f"cmd role remove-role-holder {_ASSISTANT_ROLE} {APP}")
        self.kill_apollo()
        self._hermes.finish_work()
        self._llm.reset()
        self.allow_microphone()
        self.allow_bubble(is_allowed=True)
        self.set_preference(app_preferences.OPENS_IN_LIVE, value=False)
        self.set_preference(app_preferences.HANGS_UP_WHEN_QUIET, value=True)
        self._run_as_app(
            app_preferences.forget_assistant_text_command(app_preferences.AGENT_NAME)
        )
        self._run_as_app(f"rm -f {app_preferences.APP_FILE}")
        self.set_introduced(value=True)
        self.shell(f"cmd role add-role-holder {_ASSISTANT_ROLE} {APP}")
        self._old_news = self._news()
        self._start_apollo()

    # What the phone, the user and the voice do.

    def shell(self, command: str) -> str:
        return self._phone.shell(self._serial, command)

    def pause(self, seconds: float) -> None:
        self._clock.sleep(seconds)

    def set_preference(self, name: str, *, value: bool) -> None:
        self._run_as_app(app_preferences.assistant_command(name, value=value))

    def set_introduced(self, *, value: bool) -> None:
        self._set_app_preference(app_preferences.INTRODUCED, value=value)

    def allow_microphone(self) -> None:
        permission = "android.permission.RECORD_AUDIO"
        flags = "user-set user-fixed"
        self.shell(f"pm clear-permission-flags {APP} {permission} {flags}")
        self.shell(f"pm grant {APP} {permission}")

    def forbid_microphone(self) -> None:
        self.shell(f"pm revoke {APP} android.permission.RECORD_AUDIO")

    def allow_bubble(self, *, is_allowed: bool) -> None:
        mode = "allow" if is_allowed else "deny"
        self.shell(f"appops set {APP} SYSTEM_ALERT_WINDOW {mode}")

    def allow_phone_control(self) -> None:
        self._set_app_preference(app_preferences.CONTROLS_PHONE, value=True)
        self.restart_apollo()
        self.shell(
            f"settings put secure enabled_accessibility_services {_ACCESSIBILITY}"
        )
        self.shell("settings put secure accessibility_enabled 1")

    def open_apollo(self) -> None:
        self.shell(f"am start -W -n {_ACTIVITY}")

    def name_agent(self, name: str) -> None:
        self.open_apollo()
        self.tap("Conversations")
        self.tap("Settings")
        self.tap("Agent name")
        self.see("Save")
        self.shell(f"input text {shlex.quote(name)}")
        self.tap("Save")
        self.see(name)

    def open_newest_chat(self) -> None:
        self.open_apollo()
        self._touch(min(self._see_all(_CHAT_TITLE), key=_height).center)

    def kill_apollo(self) -> None:
        self.shell(f"am force-stop {APP}")

    def restart_apollo(self) -> None:
        self.kill_apollo()
        self._start_apollo()

    def hold_power(self) -> None:
        self._press(_KEY_ASSISTANT)

    def go_back(self) -> None:
        self._press(_KEY_BACK)

    def go_home(self) -> None:
        """Leave the app in front, and wait until that can't close a new card."""
        self._press(_KEY_HOME)
        self.pause(2 * BRIEF_SECONDS)

    def wake(self) -> None:
        self._press(_KEY_WAKE)
        self.shell("wm dismiss-keyguard")
        self._wait_for_unlocked()

    def lock(self) -> None:
        self.shell(f"locksettings set-pin {PIN}")
        self._press(_KEY_SLEEP)
        self.pause(2 * BRIEF_SECONDS)
        self._press(_KEY_WAKE)

    def unlock(self) -> None:
        self.shell("wm dismiss-keyguard")
        self.see("Enter PIN")
        self.shell(f"input text {PIN}")
        self._press(_KEY_ENTER)
        self._wait_for_unlocked()

    def turn_phone(self, *, is_sideways: bool) -> None:
        self.shell(f"settings put system user_rotation {int(is_sideways)}")
        turned = "ROTATION_90" if is_sideways else "ROTATION_0"
        self.wait_until(
            f"the screen at {turned}",
            lambda: f"mCurrentRotation={turned}" in self.shell("dumpsys window"),
        )

    def set_offline(self, *, is_offline: bool) -> None:
        mode = "enable" if is_offline else "disable"
        self.shell(f"cmd connectivity airplane-mode {mode}")

    def receive_phone_call(self) -> None:
        self._phone.console(self._serial, f"gsm call {CALLER}")
        self.pause(4 * BRIEF_SECONDS)
        self._press(_KEY_ANSWER)

    def end_phone_call(self) -> None:
        self._phone.console(self._serial, f"gsm cancel {CALLER}")

    def open_card(self) -> None:
        self.hold_power()
        self.see("Talk live")

    def tap_beside(self, landmark: str, label: str) -> None:
        """Tap the button with this label that is level with another text."""
        level = self.see(landmark).center.y
        buttons = self._see_all(label)
        self._touch(min(buttons, key=lambda it: abs(it.center.y - level)).center)

    def tap(self, label: str) -> None:
        self._touch(self.see(label).center)

    def start_live(self) -> None:
        self.open_card()
        self.tap("Talk live")
        self.see_bubble("listening")

    def tap_bubble(self) -> None:
        self._touch(self.see(BUBBLE).center)

    def tap_bubble_twice(self) -> None:
        center = self.see(BUBBLE).center
        self._touch(center)
        self._touch(center)

    def drag_bubble_to_the_x(self) -> None:
        start = self.see(BUBBLE).center
        width, height = self.screen_size()
        self._drag(start, device_domain.Point(width // 2, round(height * _X_HEIGHT)))

    def drag_bubble(self, target: device_domain.Point) -> None:
        self._drag(self.see(BUBBLE).center, target)

    def screen_size(self) -> tuple[int, int]:
        width, _, height = self.shell("wm size").split()[-1].partition("x")
        return int(width), int(height)

    def touch(self, point: device_domain.Point) -> None:
        self._touch(point)

    def tap_sharing_button(self) -> None:
        """Hold the bubble and tap the button that appears beside it."""
        self._hold(self.see(BUBBLE).center)
        self.wait_until(
            "the sharing button", lambda: bool(self.windows_called(_SHARING_BUTTON))
        )
        left, top, right, bottom = self.windows_called(_SHARING_BUTTON)[0]
        self._touch(device_domain.Point((left + right) // 2, (top + bottom) // 2))

    def accept_sharing(self) -> None:
        self.tap("Share one app")
        self.tap("Share entire screen")
        self.tap("Share screen")

    def is_screen_captured(self) -> bool:
        return APP in self.shell("dumpsys media_projection")

    def open_settings(self) -> None:
        self.shell("am start -W -a android.settings.SETTINGS")

    def show_note(self, text: str) -> None:
        """Choose what the fast model finds on the next shared screen."""
        self._voice.queue_look(voice_domain.Look("note", text))

    def refuse_note(self, refused_as: str) -> None:
        self._voice.queue_look(voice_domain.Look("note", refuse_as=refused_as))

    def show_answer(self, text: str | None) -> None:
        """Choose the fast model's next answer. Without one, Hermes gets it."""
        self._voice.queue_look(voice_domain.Look("question", text))

    def script_voice(self, *steps: Mapping[str, object], **more: object) -> None:
        idle = {"do": "wait", "seconds": 600}
        self._voice.queue_scripts(({"steps": [*steps, idle], **more},))

    def refuse_calls(self, refused_as: str) -> None:
        self._voice.queue_scripts(({"refuse": {"as": refused_as}},))

    def use_up_voice(self, resets_at: int) -> None:
        self._voice.set_allowance(voice_domain.Allowance(100, resets_at))

    def refill_voice(self) -> None:
        self._voice.set_allowance(voice_domain.Allowance(0))

    def cue(self) -> None:
        self._voice.cue()

    def script_hermes(self, *replies: llm_domain.ScriptedReply) -> None:
        self._llm.queue_replies(replies)

    # What there is to see.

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

    def see_microphone_free(self) -> None:
        self.wait_until(
            "that Apollo's microphone service has stopped",
            lambda: "LiveService" not in self.shell(f"dumpsys activity services {APP}"),
        )

    def see_call(self, state: str) -> voice_domain.VoiceCall:
        self.wait_until(f"a call that is {state}", lambda: self._call_is(state))
        return self._voice.call()

    def call(self) -> voice_domain.VoiceCall:
        return self._voice.call()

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
        """Count chats that only now have news, as the bubble's droplet sees them."""
        return len(self._news() - self._old_news)

    def windows_called(self, title: str) -> tuple[tuple[int, int, int, int], ...]:
        """Find Apollo's windows without the reader that turns phone control off."""
        frames: list[tuple[int, int, int, int]] = []
        is_wanted = False
        for line in self.shell("dumpsys window windows").splitlines():
            if line.startswith("  Window #"):
                is_wanted = title in line
            elif is_wanted and " frame=" in line:
                numbers = line.split(" frame=[", 1)[1].split("]", 2)
                left, top = map(int, numbers[0].split(","))
                right, bottom = map(int, numbers[1].lstrip("[").split(","))
                frames.append((left, top, right, bottom))
                is_wanted = False
        return tuple(frames)

    def shoot(self, what: str) -> None:
        path = self._folder / f"{self._name}-{len(self.pictures) + 1}-{what}.png"
        self._phone.screenshot(self._serial, path)
        self.pictures.append(path.name)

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

    def _start_apollo(self) -> None:
        self.open_apollo()
        self.wait_until(
            "that Android can open the card again",
            lambda: "mBound=true mService=android" in self._assistant_service(),
        )
        self.go_home()

    def _wait_for_unlocked(self) -> None:
        self.wait_until(
            "that the phone is unlocked",
            lambda: (
                "mKeyguardShowing=true" not in self.shell("dumpsys activity activities")
            ),
        )

    def _assistant_service(self) -> str:
        return self.shell("dumpsys voiceinteraction")

    def _see_all(
        self, label: str, seconds: float = WAIT_SECONDS
    ) -> tuple[device_domain.Element, ...]:
        """Wait until a label stands still, because cards slide in."""
        reads: list[tuple[device_domain.Element, ...]] = []

        def is_steady() -> bool:
            reads.append(self._read(label))
            last = reads[-_STEADY_READS:]
            return bool(last[-1]) and len(last) == _STEADY_READS and last[0] == last[1]

        self.wait_until(f"{label!r} on the screen", is_steady, seconds)
        return reads[-1]

    def _windows(self) -> tuple[device_domain.Element, ...]:
        reads: list[tuple[device_domain.Element, ...]] = []

        def is_readable() -> bool:
            try:
                reads.append(self._phone.read_windows(self._serial))
            except device_domain.ScreenUnreadableError:
                return False
            return True

        self.wait_until("a readable screen", is_readable)
        return reads[-1]

    def _read(self, label: str) -> tuple[device_domain.Element, ...]:
        return device_domain.find_by_label(self._windows(), label)

    def _call_is(self, state: str) -> bool:
        return bool(self._voice.calls()) and self._voice.call().state == state

    def _news(self) -> frozenset[str]:
        stored = self._run_as_app(f"cat {app_preferences.ASSISTANT_FILE} || true")
        return frozenset(
            part.split('"', 1)[0] for part in stored.split('name="news.')[1:]
        )

    def _set_app_preference(self, name: str, *, value: bool) -> None:
        self._run_as_app(app_preferences.app_command(name, value=value))

    def _run_as_app(self, command: str) -> str:
        return self.shell(f"run-as {APP} sh -c {shlex.quote(command)}")

    def _press(self, key: int) -> None:
        self.shell(f"input keyevent {key}")

    def _touch(self, point: device_domain.Point) -> None:
        self._mouse(point, _LEFT_BUTTON)
        self._mouse(point, _NO_BUTTON)

    def _hold(self, point: device_domain.Point) -> None:
        self._mouse(point, _LEFT_BUTTON)
        self._clock.sleep(BRIEF_SECONDS)
        self._mouse(point, _NO_BUTTON)

    def _drag(self, start: device_domain.Point, end: device_domain.Point) -> None:
        self._mouse(start, _LEFT_BUTTON)
        for step in range(1, _DRAG_STEPS + 1):
            self._mouse(
                device_domain.Point(
                    start.x + (end.x - start.x) * step // _DRAG_STEPS,
                    start.y + (end.y - start.y) * step // _DRAG_STEPS,
                ),
                _LEFT_BUTTON,
            )
            self._clock.sleep(BRIEF_SECONDS / 20)
        self._clock.sleep(BRIEF_SECONDS / 2)
        self._mouse(end, _NO_BUTTON)

    def _mouse(self, point: device_domain.Point, buttons: int) -> None:
        # adb's own taps start a process on the phone, too slow for a double tap.
        self._phone.console(
            self._serial, f"event mouse {point.x} {point.y} 0 {buttons}"
        )


def _height(element: device_domain.Element) -> int:
    return element.center.y
