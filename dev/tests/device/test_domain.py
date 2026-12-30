from __future__ import annotations

import dataclasses
from typing import TYPE_CHECKING

import pytest

from apollo_dev.device import domain
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib

_SERIAL = "emulator-5558"
_CODE = "apollo://pair?v=1&psk=synthetic"


def _element(*labels: str, x: int = 100, y: int = 200) -> domain.Element:
    return domain.Element(labels, domain.Point(x, y))


class FakeClock:
    def __init__(self) -> None:
        self._seconds = 0.0

    def now(self) -> float:
        self._seconds += 0.5
        return self._seconds

    def sleep(self, seconds: float) -> None:
        self._seconds += seconds


class FakeEmulators:
    def __init__(self, *running: str) -> None:
        self.running = {avd: _emulator(avd) for avd in running}
        self.has_crashed = False

    def find(self, avd: str) -> domain.Emulator | None:
        return None if self.has_crashed else self.running.get(avd)

    def start(self, avd: str, android: str) -> domain.Emulator:
        del android
        return self.running.setdefault(avd, _emulator(avd))

    def remove(self, avd: str) -> None:
        self.running.pop(avd, None)

    def recent_log(self, avd: str) -> str:
        return f"{avd}: not enough disk space"


def _emulator(avd: str) -> domain.Emulator:
    return domain.Emulator(avd, pid=4242, console_port=5558, grpc_port=8558)


class FakeDriver:
    def __init__(
        self,
        *screens: tuple[domain.Element, ...] | domain.ScreenUnreadableError,
        android: int = 37,
        boots_after_checks: int = 0,
    ) -> None:
        self._screens = list(screens)
        self._android = android
        self._checks_until_boot = boots_after_checks
        self.installed: list[tuple[str, str, bool]] = []
        self.taps: list[domain.Point] = []

    def is_booted(self, serial: str) -> bool:
        assert serial == _SERIAL
        self._checks_until_boot -= 1
        return self._checks_until_boot < 0

    def android_version(self, serial: str) -> int:
        del serial
        return self._android

    def install(self, serial: str, apk: pathlib.Path, *, should_grant: bool) -> None:
        self.installed.append((serial, apk.name, should_grant))

    def relaunch_app(self, serial: str) -> None:
        del serial

    def allow_local_network(self, serial: str) -> None:
        del serial

    def read_screen(self, serial: str) -> tuple[domain.Element, ...]:
        del serial
        screen = self._screens.pop(0) if len(self._screens) > 1 else self._screens[0]
        if isinstance(screen, domain.ScreenUnreadableError):
            raise screen
        return screen

    def tap(self, serial: str, point: domain.Point) -> None:
        assert serial == _SERIAL
        self.taps.append(point)

    def screenshot(self, serial: str, output: pathlib.Path) -> None:
        output.write_text(f"screenshot of {serial}")

    def record(self, serial: str, output: pathlib.Path, seconds: int) -> None:
        output.write_text(f"{seconds} s of {serial}")


class FakeHermes:
    def __init__(self) -> None:
        self.paired = {"old-tablet"}

    def issue_code(self, task_id: str) -> str:
        del task_id
        return _CODE

    def paired_device_ids(self, task_id: str) -> frozenset[str]:
        del task_id
        return frozenset(self.paired)


class FakeClipboard:
    def __init__(self) -> None:
        self.text = ""

    def write(self, emulator: domain.Emulator, text: str) -> None:
        assert emulator.grpc_port == 8558
        self.text = text


class FakeApolloApp(FakeDriver):
    def __init__(self, clipboard: FakeClipboard, hermes: FakeHermes) -> None:
        super().__init__(())
        self._clipboard = clipboard
        self._hermes = hermes
        self._pasted = ""
        self._may_reach_relay = False
        self.page = "home screen"

    def relaunch_app(self, serial: str) -> None:
        del serial
        self.page = "welcome"

    def allow_local_network(self, serial: str) -> None:
        del serial
        self._may_reach_relay = True

    def read_screen(self, serial: str) -> tuple[domain.Element, ...]:
        del serial
        pages = {
            "welcome": (_element("Pair with Hermes", y=1),),
            "scan": (_element("Paste pairing code", y=2),),
            "paste": (
                _element("Paste pairing code", y=9),
                _element("Paste from clipboard", y=3),
            ),
            "pasted": (_element("Pair with Hermes", y=4),),
            "permission": (_element("Allow", y=7),),
            "paired": (_element("Continue", y=5),),
            "chats": (_element("New chat", y=6),),
        }
        return pages[self.page]

    def tap(self, serial: str, point: domain.Point) -> None:
        del serial
        after_code = "paired" if self._may_reach_relay else "permission"
        self.page = {1: "scan", 2: "paste", 3: "pasted", 4: after_code, 5: "chats"}[
            point.y
        ]
        if self.page == "pasted":
            self._pasted = self._clipboard.text
        if self.page == "paired" and self._pasted == _CODE:
            self._hermes.paired.add("new-phone")


def _controller(
    driver: FakeDriver,
    emulators: FakeEmulators | None = None,
    clipboard: FakeClipboard | None = None,
    hermes: FakeHermes | None = None,
) -> domain.DeviceController:
    return domain.DeviceController(
        domain.DevicePorts(
            emulators=FakeEmulators("apollo-demo") if emulators is None else emulators,
            driver=driver,
            clipboard=FakeClipboard() if clipboard is None else clipboard,
            pairing=FakeHermes() if hermes is None else hermes,
            clock=FakeClock(),
        )
    )


class TestUp:
    def test_should_return_the_device_once_it_has_booted(self) -> None:
        emulators = FakeEmulators()
        controller = _controller(FakeDriver(boots_after_checks=3), emulators)

        device = controller.up("demo")

        assert device == domain.DeviceInfo("demo", _SERIAL, 37)
        assert set(emulators.running) == {"apollo-demo"}

    def test_should_show_the_emulator_log_when_it_stops_while_booting(self) -> None:
        emulators = FakeEmulators()
        emulators.has_crashed = True

        with pytest.raises(domain.DeviceError, match="not enough disk space"):
            _controller(FakeDriver(boots_after_checks=3), emulators).up("demo")

    def test_should_give_up_on_a_boot_that_never_ends(self) -> None:
        with pytest.raises(domain.DeviceError, match="did not boot within 600 s"):
            _controller(FakeDriver(boots_after_checks=10_000)).up("demo")

    def test_should_refuse_a_device_that_runs_another_android(self) -> None:
        with pytest.raises(domain.DeviceError, match="already runs Android API 37"):
            _controller(FakeDriver(android=37)).up("demo", "38")

    def test_should_accept_a_minor_version_of_the_android_that_runs(self) -> None:
        device = _controller(FakeDriver(android=37)).up("demo", "37.0")

        assert device == domain.DeviceInfo("demo", _SERIAL, 37)

    def test_should_reject_a_task_id_that_is_no_valid_name(self) -> None:
        with pytest.raises(stack_domain.InvalidTaskIdError):
            _controller(FakeDriver()).up("../demo")


class TestInstall:
    def test_should_install_the_apk(self, tmp_path: pathlib.Path) -> None:
        apk = tmp_path / "app.apk"
        apk.touch()
        driver = FakeDriver()

        _controller(driver).install("demo", apk, should_grant=False)

        assert driver.installed == [(_SERIAL, "app.apk", False)]


class TestTap:
    def test_should_prefer_a_whole_label_over_part_of_a_longer_one(self) -> None:
        driver = FakeDriver(
            (_element("Settings and more", y=1), _element("Settings", y=2)),
        )

        tapped = _controller(driver).tap("demo", "Settings")

        assert tapped == domain.Tapped(
            "demo", _SERIAL, "Settings", domain.Point(100, 2)
        )
        assert driver.taps == [domain.Point(100, 2)]

    @pytest.mark.parametrize("label", ["Weekend 🏔️ trip", "trip\n2 unread", "unread"])
    def test_should_find_one_line_or_part_of_a_label(self, label: str) -> None:
        driver = FakeDriver((_element("Weekend 🏔️ trip\n2 unread", y=7),))

        _controller(driver).tap("demo", label)

        assert driver.taps == [domain.Point(100, 7)]

    def test_should_wait_until_a_moving_button_has_settled(self) -> None:
        driver = FakeDriver(
            (_element("Send", y=900),),
            (_element("Send", y=500),),
            (_element("Send", y=300),),
        )

        _controller(driver).tap("demo", "Send")

        assert driver.taps == [domain.Point(100, 300)]

    def test_should_read_again_when_the_screen_could_not_be_read(self) -> None:
        driver = FakeDriver(
            domain.ScreenUnreadableError("could not get idle state"),
            (_element("Send"),),
        )

        _controller(driver).tap("demo", "Send")

        assert driver.taps == [domain.Point(100, 200)]

    def test_should_list_what_is_on_screen_when_nothing_carries_the_label(
        self,
    ) -> None:
        driver = FakeDriver((_element("System UI isn't responding"), _element("Wait")))

        with pytest.raises(domain.DeviceError) as raised:
            _controller(driver).tap("demo", "Send")

        assert str(raised.value) == (
            "Found nothing to tap labelled 'Send'. "
            "On screen: \"System UI isn't responding\", 'Wait'"
        )
        assert driver.taps == []

    def test_should_ask_which_one_when_several_carry_the_label(self) -> None:
        driver = FakeDriver((_element("Copy", y=1), _element("Copy", y=2)))

        with pytest.raises(
            domain.DeviceError,
            match=r"1: 'Copy' at \(100, 1\), 2: 'Copy' at \(100, 2\)",
        ):
            _controller(driver).tap("demo", "Copy")

        assert driver.taps == []

    def test_should_tap_the_chosen_one_of_several(self) -> None:
        driver = FakeDriver((_element("Copy", y=1), _element("Copy", y=2)))

        _controller(driver).tap("demo", "Copy", nth=2)

        assert driver.taps == [domain.Point(100, 2)]

    def test_should_refuse_a_choice_beyond_the_last_one(self) -> None:
        driver = FakeDriver((_element("Copy"),))

        with pytest.raises(domain.DeviceError, match="no --nth 2"):
            _controller(driver).tap("demo", "Copy", nth=2)

    def test_should_refuse_an_empty_label(self) -> None:
        with pytest.raises(stack_domain.InvalidArgumentError):
            _controller(FakeDriver((_element("Copy"),))).tap("demo", " ")

    def test_should_say_when_no_device_is_running(self) -> None:
        controller = _controller(FakeDriver(), FakeEmulators("apollo-other"))

        with pytest.raises(domain.DeviceError, match="No device is running for 'demo'"):
            controller.tap("demo", "Send")


class TestPair:
    def test_should_paste_the_code_and_leave_the_app_on_its_chats(self) -> None:
        clipboard, hermes = FakeClipboard(), FakeHermes()
        app = FakeApolloApp(clipboard, hermes)

        paired = _controller(app, clipboard=clipboard, hermes=hermes).pair("demo")

        assert paired == domain.PairedDevice("demo", _SERIAL, "new-phone")
        assert app.page == "chats"

    def test_should_say_what_is_on_screen_when_hermes_sees_no_new_device(self) -> None:
        clipboard = FakeClipboard()
        app = FakeApolloApp(clipboard, FakeHermes())

        with pytest.raises(domain.DeviceError, match="On screen: 'Continue'"):
            _controller(app, clipboard=clipboard).pair("demo")


class TestCapture:
    def test_should_save_a_screenshot(self, tmp_path: pathlib.Path) -> None:
        output = tmp_path / "home.png"

        saved = _controller(FakeDriver()).shot("demo", output)

        assert saved == domain.SavedFile("demo", _SERIAL, str(output))
        assert output.read_text() == f"screenshot of {_SERIAL}"

    def test_should_record_for_the_given_time(self, tmp_path: pathlib.Path) -> None:
        output = tmp_path / "scroll.mp4"

        _controller(FakeDriver()).record("demo", output, 180)

        assert output.read_text() == f"180 s of {_SERIAL}"

    def test_should_refuse_to_record_longer_than_android_can(
        self, tmp_path: pathlib.Path
    ) -> None:
        with pytest.raises(stack_domain.InvalidArgumentError, match="not 181"):
            _controller(FakeDriver()).record("demo", tmp_path / "long.mp4", 181)


class TestDown:
    def test_should_remove_only_the_device_of_the_task(self) -> None:
        emulators = FakeEmulators("apollo-demo", "apollo-other")

        removed = _controller(FakeDriver(), emulators).down("demo")

        assert dataclasses.asdict(removed) == {"task_id": "demo", "status": "down"}
        assert set(emulators.running) == {"apollo-other"}
