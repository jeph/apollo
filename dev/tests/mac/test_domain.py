from __future__ import annotations

import contextlib
import dataclasses
import struct
from typing import TYPE_CHECKING

import pytest

from apollo_dev.mac import cost, domain, keys
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Generator, Mapping


class FakeClock:
    def __init__(self) -> None:
        self.time = 0.0

    def now(self) -> float:
        return self.time

    def sleep(self, seconds: float) -> None:
        self.time += seconds


@dataclasses.dataclass
class FakeLaunch:
    outcome: domain.LaunchState

    def state(self) -> domain.LaunchState:
        return self.outcome

    def log(self) -> str:
        return "disk is full"


class FakeMachines:
    def __init__(self, *outcomes: domain.LaunchState) -> None:
        self.states: dict[str, domain.VmState] = {}
        self._outcomes = list(outcomes)

    @contextlib.contextmanager
    def reserve(self, vm: str) -> Generator[None]:
        del vm
        yield

    def state(self, vm: str) -> domain.VmState:
        return self.states.get(vm, domain.VmState.MISSING)

    def address(self, vm: str) -> str:
        del vm
        return "192.168.64.7"

    def clone(self, vm: str) -> None:
        self.states[vm] = domain.VmState.STOPPED

    def launch(self, vm: str) -> FakeLaunch:
        outcome = (
            self._outcomes.pop(0) if self._outcomes else domain.LaunchState.RUNNING
        )
        if outcome is domain.LaunchState.RUNNING:
            self.states[vm] = domain.VmState.RUNNING
        return FakeLaunch(outcome)

    def remove(self, vm: str) -> None:
        self.states.pop(vm, None)

    def remove_and_end_launch(self, vm: str) -> None:
        self.remove(vm)


def _window(pid: int) -> domain.Window:
    return domain.Window(7, "Apollo Dev", pid, "", 0, 1.0, 0, 34, 1024, 662)


_PIP = domain.Window(8, "Apollo Dev", 321, "", 25, 1.0, 800, 300, 200, 200)
_STATUS_ICON = domain.Window(9, "Apollo Dev", 321, "", 25, 1.0, 700, 0, 30, 30)


def _video(pictures: int) -> bytes:
    """Lay boxes out as macOS does, with the sound's track after the picture's."""
    box = struct.pack(">3I", 0, 0, pictures)
    for name in (b"stsz", b"stbl", b"minf", b"mdia", b"trak"):
        box = struct.pack(">I4s", len(box) + 8, name) + box
    sound = struct.pack(">I4s", 8, b"trak")
    film = struct.pack(">I4s", len(box) + 16, b"moov") + box + sound
    return struct.pack(">I4sQ4s", 1, b"mdat", 20, b"stsz") + film


_USAGE = cost.Usage(900.0, 400.0, 1200.0, 180.5, (), uses_sound=False)


class FakeBridges:
    def __init__(self) -> None:
        self.connected: dict[tuple[str, str], domain.StackPorts] = {}

    def connect(self, vm: str, address: str, ports: domain.StackPorts) -> None:
        self.connected[vm, address] = ports


class FakeStack:
    def __init__(self, guest: FakeGuest) -> None:
        self._guest = guest
        self.accepted_try = 1

    def ports(self, task_id: str) -> domain.StackPorts:
        del task_id
        return domain.StackPorts((8080,), (40_000, 40_001))

    def issue_code(self, task_id: str) -> str:
        return f"code for {task_id}"

    def paired_device_ids(self, task_id: str) -> frozenset[str]:
        entered = self._guest.entered.count(f"code for {task_id}")
        new = {"new-mac"} if entered >= self.accepted_try else set()
        return frozenset({"known", *new})


class FakeGuest:
    def __init__(self, machines: FakeMachines) -> None:
        self._machines = machines
        self.ever_shows_desktop = True
        self.failure: BaseException | None = None
        self.granted: list[tuple[str, str]] = []
        self.clipboard = ""
        self.entered: list[str] = []
        self.chat: list[str] = []
        self.heard: list[str] = []
        self.is_paired = False
        self.windows = (_window(pid=321),)
        self.settings: dict[str, cost.Setting] = {}
        self.started_with: list[dict[str, cost.Setting]] = []
        self.video: bytes | None = None

    def has_desktop(self, vm: str) -> bool:
        is_running = self._machines.state(vm) is domain.VmState.RUNNING
        return is_running and self.ever_shows_desktop

    def prepare_desktop(self, vm: str) -> None:
        del vm
        if self.failure is not None:
            raise self.failure

    def install(self, vm: str, app: pathlib.Path) -> None:
        del vm, app

    def grant_permissions(self, vm: str, app: str) -> None:
        self.granted.append((vm, app))

    def open_app(self, vm: str, start: domain.AppStart) -> domain.StartedApp:
        del vm, start
        self.started_with.append(dict(self.settings))
        return domain.StartedApp(321, "/tmp/app.log")  # noqa: S108 -- never opened

    def take_picture(self, vm: str, output: pathlib.Path) -> None:
        del vm
        output.write_bytes(b"picture")

    def record_video(self, vm: str, output: pathlib.Path, seconds: int) -> None:
        del vm
        output.write_bytes(b"video" * seconds if self.video is None else self.video)

    def press(self, vm: str, chord: keys.Chord) -> None:
        del vm
        if chord == keys.parse_chord("return"):
            (self.chat if self.is_paired else self.entered).append(self.clipboard)

    def write_settings(
        self, vm: str, app: str, settings: Mapping[str, cost.Setting]
    ) -> None:
        del vm, app
        self.settings.update(settings)

    def measure_usage(self, vm: str, pid: int, seconds: int) -> cost.Usage:
        del vm, seconds
        assert pid == 321
        return _USAGE

    def set_up_sound(self, vm: str) -> None:
        del vm
        self.heard.append("silence")

    def play_into_microphone(self, vm: str, file: pathlib.Path) -> None:
        del vm
        self.heard.append(file.name)

    def forget_pairing(self, vm: str, app: str) -> None:
        del vm, app
        self.is_paired = False

    def copy_text(self, vm: str, text: str) -> None:
        del vm
        self.clipboard = text

    def click(self, vm: str, click: domain.Click) -> None:
        del vm, click

    def drag(self, vm: str, drag: domain.Drag) -> None:
        del vm, drag

    def read_screen(self, vm: str) -> domain.Screen:
        del vm
        is_on = self.settings.get("apollo.assistant.on") is True
        pip = (_PIP,) if is_on and self.is_paired else ()
        icon = (_STATUS_ICON,) if is_on else ()
        return domain.Screen("Finder", (*self.windows, *pip, *icon))


class Setup:
    def __init__(self, *outcomes: domain.LaunchState) -> None:
        self.machines = FakeMachines(*outcomes)
        self.guest = FakeGuest(self.machines)
        self.bridges = FakeBridges()
        self.stack = FakeStack(self.guest)
        self.clock = FakeClock()
        self.reports: list[str] = []
        self.macs = domain.MacController(
            domain.MacPorts(
                self.machines,
                self.guest,
                self.bridges,
                self.stack,
                self.clock,
                self.reports.append,
            )
        )


class TestUp:
    def test_should_boot_a_vm_named_after_the_task(self) -> None:
        setup = Setup()

        info = setup.macs.up("demo")

        assert info == domain.MacInfo("demo", "apollo-demo")
        assert setup.machines.states == {"apollo-demo": domain.VmState.RUNNING}
        assert setup.reports == []

    def test_should_say_once_that_it_waits_and_go_on_when_a_vm_comes_free(self) -> None:
        refused = domain.LaunchState.REFUSED
        setup = Setup(refused, refused, refused)

        setup.macs.up("demo")

        assert setup.machines.states == {"apollo-demo": domain.VmState.RUNNING}
        assert len(setup.reports) == 1
        assert "Waiting for a free VM" in setup.reports[0]

    def test_should_give_up_and_leave_nothing_when_no_vm_comes_free(self) -> None:
        setup = Setup(*[domain.LaunchState.REFUSED] * 2000)

        with pytest.raises(domain.MacError, match="No VM came free within 60 minutes"):
            setup.macs.up("demo")

        assert setup.machines.states == {}

    @pytest.mark.parametrize("state", [domain.VmState.STOPPED, domain.VmState.RUNNING])
    def test_should_keep_a_vm_that_exists_already(self, state: domain.VmState) -> None:
        setup = Setup()
        setup.machines.states["apollo-demo"] = state

        with pytest.raises(domain.MacError, match="exists already"):
            setup.macs.up("demo")

        assert setup.machines.states == {"apollo-demo": state}

    def test_should_report_why_the_vm_stopped_and_leave_nothing(self) -> None:
        setup = Setup(domain.LaunchState.STOPPED)

        with pytest.raises(domain.MacError, match="disk is full"):
            setup.macs.up("demo")

        assert setup.machines.states == {}

    def test_should_leave_nothing_when_the_desktop_never_shows(self) -> None:
        setup = Setup()
        setup.guest.ever_shows_desktop = False

        with pytest.raises(domain.MacError, match="no desktop within 600 s"):
            setup.macs.up("demo")

        assert setup.machines.states == {}

    def test_should_leave_nothing_when_interrupted(self) -> None:
        setup = Setup()
        setup.guest.failure = KeyboardInterrupt()

        with pytest.raises(KeyboardInterrupt):
            setup.macs.up("demo")

        assert setup.machines.states == {}


class TestInstall:
    def test_should_refuse_an_app_that_was_not_built(
        self, tmp_path: pathlib.Path
    ) -> None:
        with pytest.raises(stack_domain.InvalidArgumentError, match="Build it first"):
            Setup().macs.install("demo", tmp_path / "Apollo Dev.app", should_grant=True)

    @pytest.mark.parametrize(
        ("should_grant", "expected"),
        [(True, [("apollo-demo", "Apollo Dev.app")]), (False, [])],
    )
    def test_should_grant_permissions_only_when_asked_to(
        self,
        tmp_path: pathlib.Path,
        *,
        should_grant: bool,
        expected: list[tuple[str, str]],
    ) -> None:
        app = tmp_path / "Apollo Dev.app"
        app.mkdir()
        setup = Setup()
        setup.macs.up("demo")

        setup.macs.install("demo", app, should_grant=should_grant)

        assert setup.guest.granted == expected


class TestUsingAVm:
    def test_should_ask_for_up_when_the_vm_is_gone(
        self, tmp_path: pathlib.Path
    ) -> None:
        with pytest.raises(domain.MacError, match="Run 'mac up demo'"):
            Setup().macs.shot("demo", tmp_path / "screen.png")

    def test_should_ask_for_a_fresh_vm_when_it_has_stopped(self) -> None:
        setup = Setup()
        setup.machines.states["apollo-demo"] = domain.VmState.STOPPED

        with pytest.raises(
            domain.MacError, match=r"is not running\. Run 'mac down demo'"
        ):
            setup.macs.run("demo", domain.AppStart("Apollo Dev.app", {}, ()))

    @pytest.mark.parametrize("seconds", [0, 181])
    def test_should_refuse_a_recording_of_unusable_length(
        self, tmp_path: pathlib.Path, seconds: int
    ) -> None:
        setup = Setup()
        setup.macs.up("demo")

        with pytest.raises(stack_domain.InvalidArgumentError, match="between 1 and"):
            setup.macs.record("demo", tmp_path / "screen.mp4", seconds)

    @pytest.mark.parametrize("seconds", [-1.0, 60.5, float("nan")])
    def test_should_refuse_a_drag_of_unusable_length(self, seconds: float) -> None:
        drag = domain.Drag(domain.Point(1, 2), domain.Point(3, 4), seconds)

        with pytest.raises(stack_domain.InvalidArgumentError, match="Drag for 0 to 60"):
            Setup().macs.drag("demo", drag)


class TestPair:
    def test_should_connect_the_stack_and_enter_its_code(self) -> None:
        setup = Setup()
        setup.macs.up("demo")

        paired = setup.macs.pair("demo", "Apollo Dev.app", "chat")

        assert paired == domain.PairedMac("demo", "apollo-demo", "new-mac")
        assert setup.bridges.connected == {
            ("apollo-demo", "192.168.64.7"): domain.StackPorts(
                (8080,), (40_000, 40_001)
            )
        }
        assert setup.guest.clipboard == ""

    def test_should_pair_an_app_again_that_is_already_paired(self) -> None:
        setup = Setup()
        setup.guest.is_paired = True
        setup.macs.up("demo")

        setup.macs.pair("demo", "Apollo Dev.app", "demo")

        assert setup.guest.chat == []

    def test_should_enter_the_code_again_when_the_app_was_too_busy(self) -> None:
        setup = Setup()
        setup.stack.accepted_try = 2
        setup.macs.up("demo")

        assert setup.macs.pair("demo", "Apollo Dev.app", "demo").device_id == "new-mac"

    def test_should_give_up_without_leaving_the_code_on_the_clipboard(self) -> None:
        setup = Setup()
        setup.stack.accepted_try = 99
        setup.macs.up("demo")

        with pytest.raises(domain.MacError, match="did not see the app pair"):
            setup.macs.pair("demo", "Apollo Dev.app", "demo")

        assert setup.guest.clipboard == ""

    def test_should_say_when_the_app_shows_no_window(self) -> None:
        setup = Setup()
        setup.guest.windows = (_window(pid=5),)
        setup.macs.up("demo")

        with pytest.raises(domain.MacError, match="no window within 60 s"):
            setup.macs.pair("demo", "Apollo Dev.app", "demo")

        assert setup.guest.entered == []


class TestSound:
    def test_should_set_up_the_sound_before_it_plays(
        self, tmp_path: pathlib.Path
    ) -> None:
        setup = Setup()
        setup.macs.up("demo")
        file = tmp_path / "talk.aiff"
        file.touch()

        setup.macs.sound("demo", file)

        assert setup.guest.heard == ["silence", "talk.aiff"]

    def test_should_refuse_a_missing_file_before_it_changes_the_vm(
        self, tmp_path: pathlib.Path
    ) -> None:
        setup = Setup()
        setup.macs.up("demo")

        with pytest.raises(stack_domain.InvalidArgumentError, match="no sound file"):
            setup.macs.sound("demo", tmp_path / "talk.aiff")

        assert setup.guest.heard == []


class TestCost:
    def test_should_measure_each_situation_with_its_own_settings(
        self, tmp_path: pathlib.Path
    ) -> None:
        setup = Setup()
        setup.guest.video = _video(pictures=75)
        setup.guest.is_paired = True
        setup.macs.up("demo")
        situations = (cost.Situation.ASLEEP, cost.Situation.REST, cost.Situation.OFF)

        measured = setup.macs.measure_cost(
            "demo", "Apollo Dev.app", cost.Options(30, situations), tmp_path
        )

        assert measured.costs == dict.fromkeys(situations, cost.Cost(_USAGE, 150.0))
        asleep, rest, off = setup.guest.started_with
        assert (asleep["pip.awake"], rest["pip.awake"]) == (0, -1)
        assert (rest["apollo.assistant.on"], off["apollo.assistant.on"]) == (
            True,
            False,
        )
        assert {file.name for file in tmp_path.iterdir()} == {
            f"{situation}.{kind}" for situation in situations for kind in ("png", "mp4")
        }

    @pytest.mark.parametrize("situation", [cost.Situation.REST, cost.Situation.CALL])
    def test_should_not_measure_without_pip(
        self, tmp_path: pathlib.Path, situation: cost.Situation
    ) -> None:
        setup = Setup()
        setup.guest.video = _video(pictures=75)
        setup.macs.up("demo")

        with pytest.raises(domain.MacError, match="Pip wasn't on the screen"):
            setup.macs.measure_cost(
                "demo", "Apollo Dev.app", cost.Options(30, (situation,)), tmp_path
            )

    def test_should_not_measure_a_call_that_never_started(
        self, tmp_path: pathlib.Path
    ) -> None:
        setup = Setup()
        setup.guest.video = _video(pictures=75)
        setup.guest.is_paired = True
        setup.macs.up("demo")
        call = cost.Options(30, (cost.Situation.CALL,))

        with pytest.raises(domain.MacError, match="No call was on"):
            setup.macs.measure_cost("demo", "Apollo Dev.app", call, tmp_path)

    def test_should_report_a_recording_that_it_cannot_read(
        self, tmp_path: pathlib.Path
    ) -> None:
        setup = Setup()
        setup.macs.up("demo")

        with pytest.raises(domain.MacError, match="The recording has no 'moov'"):
            setup.macs.measure_cost("demo", "Apollo Dev.app", cost.Options(), tmp_path)

    @pytest.mark.parametrize("seconds", [9, 61])
    def test_should_refuse_an_unusable_time(
        self, tmp_path: pathlib.Path, seconds: int
    ) -> None:
        with pytest.raises(stack_domain.InvalidArgumentError, match="Measure for 10"):
            Setup().macs.measure_cost("demo", "A.app", cost.Options(seconds), tmp_path)


class TestDown:
    def test_should_delete_only_the_vm_of_the_task(self) -> None:
        setup = Setup()
        setup.macs.up("one")
        setup.macs.up("two")

        setup.macs.down("one")

        assert setup.machines.states == {"apollo-two": domain.VmState.RUNNING}

    def test_should_be_safe_to_repeat(self) -> None:
        assert Setup().macs.down("demo") == domain.MacRemoved("demo", "down")
