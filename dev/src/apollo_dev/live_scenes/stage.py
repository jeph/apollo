from __future__ import annotations

import contextlib
import dataclasses
import re
import shlex
from typing import TYPE_CHECKING

from apollo_dev.device import adb_adapter
from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import app_preferences, call_log, domain
from apollo_dev.voice import domain as voice_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Callable, Mapping

    from apollo_dev.live_scenes import practice_page
    from apollo_dev.llm import domain as llm_domain
    from apollo_dev.skydive import domain as skydive_domain

APP = adb_adapter.APP_PACKAGE
BUBBLE = "Apollo Live"
CALLER = "5551234"
PIN = "1234"
WAIT_SECONDS = 60.0
BRIEF_SECONDS = 1.0
_GOING_DOWN_SECONDS = 10.0
_BOOT_SECONDS = 600.0

_ACCESSIBILITY = f"{APP}/io.jeph.apollo.control.ApolloAccessibilityService"
_ASSISTANT_ROLE = "android.app.role.ASSISTANT"
_KEY_ASSISTANT = 219
_KEY_WAKE = 224
_KEY_SLEEP = 223
_KEY_HOME = 3
_KEY_ANSWER = 5
_KEY_ENTER = 66
_CHAT_TITLE = "Fake LLM"
_LEFT_BUTTON = 1
_NO_BUTTON = 0
_DRAG_STEPS = 12
_X_HEIGHT = 0.907
_CONTROL_WINDOW = "Apollo mobile control"
_STOP_FROM_RIGHT = 0.08

_CONTROL_SECONDS = 180.0


@dataclasses.dataclass(frozen=True)
class Ports:
    driver: domain.SceneDriver
    voice: voice_domain.FakeVoiceClient
    skydive: skydive_domain.FakeSkydiveClient
    page: practice_page.PracticePage
    llm: llm_domain.FakeLlmClient
    hermes: domain.Hermes
    clock: device_domain.Clock


class Stage:
    """Everything a scene can do to the device, the fake voice and Hermes, and see."""

    def __init__(
        self, serial: str, ports: Ports, name: str, folder: pathlib.Path
    ) -> None:
        self._serial = serial
        self._driver = ports.driver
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

    def tidy_up(self) -> None:
        """Undo what would outlast a scene: a phone call, no network, a PIN, a call."""
        self.end_phone_call()
        self.set_offline(is_offline=False)
        self.shell(f"appops set {APP} PROJECT_MEDIA default")
        self.shell("am clear-debug-app")
        self.shell(f"locksettings clear --old {PIN} || true")
        self._voice.reset()

    def prepare(
        self,
        preferences: Mapping[str, app_preferences.Value] | None = None,
        backup: str | None = None,
    ) -> None:
        """Start the app afresh with these [preferences] on top of the usual ones."""
        self.tidy_up()
        self.shell("settings put system accelerometer_rotation 0")
        self.shell("settings put system user_rotation 0")
        self.shell("settings put system screen_off_timeout 1800000")
        self.shell("settings put global hide_error_dialogs 1")
        self.hide_private_notifications(is_hidden=False)
        # The keyboard would explain handwriting, as console touches look like a pen.
        self.shell("settings put secure stylus_handwriting_enabled 0")
        self.shell("settings delete secure enabled_accessibility_services")
        self.wake()
        # Android restarts its assistant at once, which would write old settings back.
        self.shell(f"cmd role remove-role-holder {_ASSISTANT_ROLE} {APP}")
        self.kill_apollo()
        if backup is not None:
            self._run_as_app(app_preferences.back_up_command(backup))
        self._hermes.finish_work()
        self._llm.reset()
        self.allow_microphone()
        self.allow_bubble(is_allowed=True)
        self.set_preference(app_preferences.OPENS_IN_LIVE, value=False)
        self.set_preference(app_preferences.QUIET_MINUTES, value=2)
        self.set_preference(app_preferences.KEEPS_BUBBLE, value=False)
        for text in (
            app_preferences.AGENT_NAME,
            app_preferences.LAST_VIEW,
            app_preferences.HAT,
        ):
            self._run_as_app(app_preferences.forget_assistant_text_command(text))
        self._run_as_app(f"rm -f {app_preferences.APP_FILE}")
        for preference, value in (preferences or {}).items():
            self.set_preference(preference, value=value)
        self.set_introduced(value=True)
        self.shell(f"cmd role add-role-holder {_ASSISTANT_ROLE} {APP}")
        # A new assistant loses screen access, and Apollo has already started by now.
        self.allow_screen_access()
        self._old_news = self._news()
        self.restart_apollo()

    def restore_preferences(self, backup: str) -> None:
        self.shell(f"cmd role remove-role-holder {_ASSISTANT_ROLE} {APP}")
        self.kill_apollo()
        self._run_as_app(app_preferences.restore_command(backup))

    # What the device, the user and the voice do.

    def shell(self, command: str) -> str:
        return self._driver.shell(self._serial, command)

    def pause(self, seconds: float) -> None:
        self._clock.sleep(seconds)

    def set_preference(self, name: str, *, value: app_preferences.Value) -> None:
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

    def allow_screen_access(self) -> None:
        self.shell(f"appops set --uid {APP} READ_SCREEN_CONTEXT allow")

    def allow_bubble(self, *, is_allowed: bool) -> None:
        mode = "allow" if is_allowed else "deny"
        self.shell(f"appops set {APP} SYSTEM_ALERT_WINDOW {mode}")

    def allow_android_control(self) -> None:
        self._set_app_preference(app_preferences.CONTROLS_DEVICE, value=True)
        self.restart_apollo()
        self.shell(
            f"settings put secure enabled_accessibility_services {_ACCESSIBILITY}"
        )
        self.shell("settings put secure accessibility_enabled 1")
        self.see_android_control()

    def open_apollo(self) -> None:
        self.shell(f"am start -W -n {adb_adapter.APP_ACTIVITY}")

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
        self._tap_newest_chat()

    def kill_apollo(self) -> None:
        self.shell(f"am force-stop {APP}")

    def restart_apollo(self) -> None:
        self.kill_apollo()
        self._start_apollo()

    def hold_power(self) -> None:
        self._press(_KEY_ASSISTANT)

    def go_home(self) -> None:
        """Leave the app in front, and wait until that can't close a new card."""
        self._press(_KEY_HOME)
        self.pause(2 * BRIEF_SECONDS)

    def turn_screen_off(self) -> None:
        self._press(_KEY_SLEEP)

    def wake(self) -> None:
        self._press(_KEY_WAKE)
        self.shell("wm dismiss-keyguard")
        self._wait_for_unlocked()

    def hide_private_notifications(self, *, is_hidden: bool) -> None:
        """Choose whether a locked device hides what notifications call private."""
        setting = "lock_screen_allow_private_notifications"
        self.shell(f"settings put secure {setting} {int(not is_hidden)}")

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

    def turn_device(self, *, is_sideways: bool) -> None:
        self.shell(f"settings put system user_rotation {int(is_sideways)}")
        turned = "ROTATION_90" if is_sideways else "ROTATION_0"
        self.wait_until(
            f"the screen at {turned}",
            lambda: f"mCurrentRotation={turned}" in self.shell("dumpsys window"),
        )

    def restart_device(self) -> None:
        # The device may be gone before it can answer.
        with contextlib.suppress(device_domain.DeviceError):
            self.shell("svc power reboot")
        self.pause(_GOING_DOWN_SECONDS)
        self.wait_until("that the device is up", self._has_started, _BOOT_SECONDS)
        self.wake()
        self.wait_until(
            "that Android can open the card",
            lambda: "mBound=true mService=android" in self._assistant_service(),
        )

    def _has_started(self) -> bool:
        try:
            return self.shell("getprop sys.boot_completed").strip() == "1"
        except device_domain.DeviceError:
            return False

    def set_offline(self, *, is_offline: bool) -> None:
        mode = "enable" if is_offline else "disable"
        self.shell(f"cmd connectivity airplane-mode {mode}")

    def receive_phone_call(self) -> None:
        self._driver.console(self._serial, f"gsm call {CALLER}")
        self.pause(4 * BRIEF_SECONDS)
        self._press(_KEY_ANSWER)

    def end_phone_call(self) -> None:
        self._driver.console(self._serial, f"gsm cancel {CALLER}")

    def open_card(self) -> None:
        self.hold_power()
        self.see("Talk live")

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

    def type_in_card(self, text: str) -> None:
        self.tap("Ask ")
        self.shell(f"input text {shlex.quote(text)}")
        self.tap("Send message")

    def tap_bubble(self) -> None:
        self.touch(self.see(BUBBLE).center)

    def tap_beside_bubble(self, label: str) -> None:
        """Tap a button that a tap on the bubble brings up."""
        self.tap_bubble()
        self.tap(label)

    def drag_bubble_to_the_x(self) -> None:
        self.drag_to_the_x(self.see(BUBBLE))

    def drag_to_the_x(self, bubble: device_domain.Element) -> None:
        width, height = self.screen_size()
        x = device_domain.Point(width // 2, round(height * _X_HEIGHT))
        self._drag(bubble.center, x)

    def drag_bubble(self, target: device_domain.Point) -> None:
        self.drag_to(self.see(BUBBLE), target)

    def drag_to(
        self, bubble: device_domain.Element, target: device_domain.Point
    ) -> None:
        self._drag(bubble.center, target)

    def screen_size(self) -> tuple[int, int]:
        width, _, height = self.shell("wm size").split()[-1].partition("x")
        return int(width), int(height)

    def touch_control_bar(self, from_right: float = _STOP_FROM_RIGHT) -> None:
        """Touch the bar at this share of its width. By default, that is Stop."""
        bar = self.control_bar()
        if bar is None:
            msg = "Expected the mobile control bar."
            raise domain.SceneFailedError(msg)
        left, top, right, bottom = bar
        self.touch(
            device_domain.Point(
                round(right - (right - left) * from_right), (top + bottom) // 2
            )
        )

    def touch(self, point: device_domain.Point) -> None:
        self._mouse(point, _LEFT_BUTTON)
        self._mouse(point, _NO_BUTTON)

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

    def see_android_control(self) -> None:
        """Wait for mobile control, which looking at the screen turns off briefly."""
        self.wait_until(
            "that mobile control is on", self._has_android_control, _CONTROL_SECONDS
        )

    def see_microphone_free(self) -> None:
        self.wait_until(
            "that Apollo's microphone service has stopped",
            lambda: "LiveService" not in self.shell(f"dumpsys activity services {APP}"),
        )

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

    def wears(self, hat: str) -> bool:
        stored = self._run_as_app(f"cat {app_preferences.ASSISTANT_FILE}")
        return f'name="{app_preferences.HAT}">{hat}<' in stored

    def windows_called(self, title: str) -> tuple[tuple[int, int, int, int], ...]:
        """Find Apollo's windows without the reader that turns mobile control off."""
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

    def shows_window(self, title: str) -> bool:
        windows = self.shell("dumpsys window windows").split("  Window #")
        return any(
            f" {title}}}:" in window.partition("\n")[0] and "isVisible=true" in window
            for window in windows
        )

    def control_bar(self) -> tuple[int, int, int, int] | None:
        """Find the bar that says who uses the device, and its Stop."""
        width, _ = self.screen_size()
        bars = [
            frame
            for frame in self.windows_called(_CONTROL_WINDOW)
            if frame[2] - frame[0] > width // 2 and frame[3] - frame[1] < width // 2
        ]
        return bars[0] if bars else None

    def shoot(self, what: str) -> None:
        self.take_picture(what)

    def take_picture(self, what: str) -> pathlib.Path:
        path = self._folder / f"{self._name}-{len(self.pictures) + 1}-{what}.png"
        self._driver.screenshot(self._serial, path)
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

    def _has_android_control(self) -> bool:
        state = self.shell("dumpsys accessibility")
        bound = state.partition("Bound services:{")[2].partition("}")[0]
        return "Apollo" in bound

    def _start_apollo(self) -> None:
        self.open_apollo()
        self.wait_until(
            "that Android can open the card again",
            lambda: "mBound=true mService=android" in self._assistant_service(),
        )
        self.go_home()

    def _tap_newest_chat(self) -> None:
        self.touch(min(self._see_all(_CHAT_TITLE), key=_height).center)

    def _wait_for_unlocked(self) -> None:
        self.wait_until(
            "that the device is unlocked",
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

    def _windows(self) -> tuple[device_domain.Element, ...]:
        reads: list[tuple[device_domain.Element, ...]] = []

        def is_readable() -> bool:
            try:
                reads.append(self._driver.read_windows(self._serial))
            except device_domain.ScreenUnreadableError:
                return False
            return True

        self.wait_until("a readable screen", is_readable)
        return reads[-1]

    def _read(self, label: str) -> tuple[device_domain.Element, ...]:
        return device_domain.find_by_label(self._windows(), label)

    def _call_is(self, state: str) -> bool:
        return bool(self._voice.calls()) and self.call().state == state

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
        # adb's own taps start a process on the device, too slow for a drag.
        self._driver.console(
            self._serial, f"event mouse {point.x} {point.y} 0 {buttons}"
        )


def _height(element: device_domain.Element) -> int:
    return element.center.y
