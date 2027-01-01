from __future__ import annotations

import contextlib
import os
import pathlib
import signal
import subprocess
import sys
import threading
import time
from typing import TYPE_CHECKING

import pytest

from apollo_dev.mac import domain, tart_machines_adapter, vm_files

if TYPE_CHECKING:
    from collections.abc import Callable, Generator, Iterator

_FAKE_TART = pathlib.Path(__file__).with_name("fake_tart.py")
_VMS = ("apollo-one", "apollo-two", "apollo-three")


@pytest.fixture
def machines(tmp_path: pathlib.Path) -> Iterator[tart_machines_adapter.TartMachines]:
    (tmp_path / "fake_tart.py").write_text(_FAKE_TART.read_text())
    tart = tmp_path / "tart"
    tart.write_text(
        f'#!/bin/sh\nexec "{sys.executable}" "{tmp_path}/fake_tart.py" "$@"\n'
    )
    tart.chmod(0o755)
    local = tart_machines_adapter.TartMachines(
        str(tart), vm_files.VmFiles(tmp_path / "state")
    )
    yield local
    for vm in _VMS:
        local.remove(vm)


def _wait_until(is_true: Callable[[], bool]) -> None:
    deadline = time.monotonic() + 20
    while not is_true():
        assert time.monotonic() < deadline
        time.sleep(0.02)


def _settled(
    machines: tart_machines_adapter.TartMachines, vm: str, launch: domain.Launch
) -> domain.LaunchState:
    _wait_until(
        lambda: (
            launch.state() is not domain.LaunchState.RUNNING
            or machines.state(vm) is domain.VmState.RUNNING
        )
    )
    return launch.state()


@contextlib.contextmanager
def _cleanup_disturbed_by(
    number: signal.Signals, cleaned_up: threading.Event
) -> Generator[None]:
    try:
        yield
    finally:
        os.kill(os.getpid(), number)
        cleaned_up.set()


def _remove_under_sigterm(machines: tart_machines_adapter.TartMachines) -> None:
    killer = ["/bin/sh", "-c", f"sleep 0.2; kill -TERM {os.getpid()}"]
    with subprocess.Popen(killer):  # noqa: S603 -- argv is built above
        machines.remove("apollo-one")


class TestTartMachines:
    def test_should_follow_a_vm_from_clone_to_removal(
        self, machines: tart_machines_adapter.TartMachines
    ) -> None:
        before = machines.state("apollo-one")
        machines.clone("apollo-one")
        cloned = machines.state("apollo-one")
        launch = machines.launch("apollo-one")
        _settled(machines, "apollo-one", launch)
        running = machines.state("apollo-one")
        machines.remove("apollo-one")

        assert (before, cloned, running, machines.state("apollo-one")) == (
            domain.VmState.MISSING,
            domain.VmState.STOPPED,
            domain.VmState.RUNNING,
            domain.VmState.MISSING,
        )
        _wait_until(lambda: launch.state() is domain.LaunchState.STOPPED)

    def test_should_keep_the_microphone_and_speakers_of_the_host_out_of_a_vm(
        self, machines: tart_machines_adapter.TartMachines, tmp_path: pathlib.Path
    ) -> None:
        machines.clone("apollo-one")
        _settled(machines, "apollo-one", machines.launch("apollo-one"))

        assert machines.state("apollo-one") is domain.VmState.RUNNING
        assert not (tmp_path / "vms/apollo-one/shares-the-microphone").exists()

    def test_should_tell_a_refused_vm_from_one_that_failed(
        self, machines: tart_machines_adapter.TartMachines
    ) -> None:
        for vm in _VMS:
            machines.clone(vm)
        outcomes = [_settled(machines, vm, machines.launch(vm)) for vm in _VMS]
        missing = _settled(machines, "apollo-never", machines.launch("apollo-never"))

        assert outcomes == [
            domain.LaunchState.RUNNING,
            domain.LaunchState.RUNNING,
            domain.LaunchState.REFUSED,
        ]
        assert missing is domain.LaunchState.STOPPED

    def test_should_remove_nothing_when_there_is_no_such_vm(
        self, machines: tart_machines_adapter.TartMachines
    ) -> None:
        machines.remove("apollo-one")
        machines.remove_and_end_launch("apollo-one")

        assert machines.state("apollo-one") is domain.VmState.MISSING

    def test_should_remove_a_vm_that_has_only_just_begun_to_start(
        self, machines: tart_machines_adapter.TartMachines, tmp_path: pathlib.Path
    ) -> None:
        machines.clone("apollo-one")
        launch = machines.launch("apollo-one")
        _wait_until((tmp_path / "vms/apollo-one/starting").exists)

        machines.remove("apollo-one")

        assert machines.state("apollo-one") is domain.VmState.MISSING
        _wait_until(lambda: launch.state() is domain.LaunchState.STOPPED)

    def test_should_finish_a_removal_before_a_signal_stops_it(
        self, machines: tart_machines_adapter.TartMachines
    ) -> None:
        machines.clone("apollo-one")

        with (
            pytest.raises(domain.MacError, match="SIGTERM"),
            machines.reserve("apollo-one"),
        ):
            _remove_under_sigterm(machines)

        assert machines.state("apollo-one") is domain.VmState.MISSING

    def test_should_let_only_one_command_start_a_vm(
        self, machines: tart_machines_adapter.TartMachines
    ) -> None:
        with (
            machines.reserve("apollo-one"),
            machines.reserve("apollo-two"),
            pytest.raises(domain.MacError, match="Another command"),
            machines.reserve("apollo-one"),
        ):
            pass

    @pytest.mark.parametrize("number", [signal.SIGINT, signal.SIGTERM, signal.SIGHUP])
    def test_should_clean_up_undisturbed_when_a_signal_repeats(
        self, machines: tart_machines_adapter.TartMachines, number: signal.Signals
    ) -> None:
        earlier = signal.getsignal(number)
        cleaned_up = threading.Event()

        with (
            pytest.raises(domain.MacError, match=number.name),
            machines.reserve("apollo-one"),
            _cleanup_disturbed_by(number, cleaned_up),
        ):
            os.kill(os.getpid(), number)

        assert cleaned_up.is_set()
        assert signal.getsignal(number) == earlier

    def test_should_end_a_launch_in_progress_by_removing_its_vm(
        self, machines: tart_machines_adapter.TartMachines
    ) -> None:
        with machines.reserve("apollo-one"):
            machines.clone("apollo-one")
            launch = machines.launch("apollo-one")
            _settled(machines, "apollo-one", launch)
            remover = threading.Thread(
                target=machines.remove_and_end_launch, args=("apollo-one",)
            )
            remover.start()
            _wait_until(lambda: launch.state() is domain.LaunchState.STOPPED)
        remover.join(timeout=20)

        assert not remover.is_alive()
        assert machines.state("apollo-one") is domain.VmState.MISSING
