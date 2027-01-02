from __future__ import annotations

import contextlib
import dataclasses
import shlex
from typing import TYPE_CHECKING

from apollo_dev.device import adb_adapter
from apollo_dev.device import domain as device_domain
from apollo_dev.live_scenes import app_preferences, domain, shared_stage

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Mapping

    from apollo_dev.live_scenes import practice_page
    from apollo_dev.skydive import domain as skydive_domain

APP = adb_adapter.APP_PACKAGE
CALLER = "5551234"
PIN = "1234"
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
_LEFT_BUTTON = 1
_NO_BUTTON = 0
_DRAG_STEPS = 12
_X_HEIGHT = 0.907
_CONTROL_WINDOW = "Apollo mobile control"
_STOP_FROM_RIGHT = 0.08

_CONTROL_SECONDS = 180.0


@dataclasses.dataclass(frozen=True)
class Ports(shared_stage.Ports):
    driver: domain.SceneDriver
    skydive: skydive_domain.FakeSkydiveClient
    page: practice_page.PracticePage


class Stage(shared_stage.SharedStage):
    """Everything a scene can do to an Android device, and see there."""

    def __init__(
        self, serial: str, ports: Ports, name: str, folder: pathlib.Path
    ) -> None:
        super().__init__(ports, name, folder)
        self._serial = serial
        self._driver = ports.driver
        self.skydive = ports.skydive
        self.page = ports.page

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
        self.pause(2 * shared_stage.BRIEF_SECONDS)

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
        self.pause(2 * shared_stage.BRIEF_SECONDS)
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
        self.pause(4 * shared_stage.BRIEF_SECONDS)
        self._press(_KEY_ANSWER)

    def end_phone_call(self) -> None:
        self._driver.console(self._serial, f"gsm cancel {CALLER}")

    def call_assistant(self) -> None:
        self.hold_power()

    def allow_microphone_when_asked(self, picture: str) -> None:
        self.see("While using the app")
        self.shoot(picture)
        self.tap("While using the app")

    def type_in_card(self, text: str) -> None:
        self.tap("Ask ")
        self.shell(f"input text {shlex.quote(text)}")
        self.tap("Send message")

    def drag_to_the_x(self, bubble: device_domain.Element) -> None:
        width, height = self.screen_size()
        x = device_domain.Point(width // 2, round(height * _X_HEIGHT))
        self._drag(bubble.center, x)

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

    # What there is to see.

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

    def describe_page(self) -> list[str]:
        lines = [str(report) for report in self.page.reports()]
        for session in self.skydive.sessions():
            lines.append(f"The Pilot session is {session.state} ({session.ended_by}).")
            lines += map(str, (*session.commands, *session.tools))
        return lines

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

    def _wait_for_unlocked(self) -> None:
        self.wait_until(
            "that the device is unlocked",
            lambda: (
                "mKeyguardShowing=true" not in self.shell("dumpsys activity activities")
            ),
        )

    def _assistant_service(self) -> str:
        return self.shell("dumpsys voiceinteraction")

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

    def _save_picture(self, path: pathlib.Path) -> None:
        self._driver.screenshot(self._serial, path)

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
            self._clock.sleep(shared_stage.BRIEF_SECONDS / 20)
        self._clock.sleep(shared_stage.BRIEF_SECONDS / 2)
        self._mouse(end, _NO_BUTTON)

    def _mouse(self, point: device_domain.Point, buttons: int) -> None:
        # adb's own taps start a process on the device, too slow for a drag.
        self._driver.console(
            self._serial, f"event mouse {point.x} {point.y} 0 {buttons}"
        )
