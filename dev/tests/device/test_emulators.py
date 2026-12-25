from __future__ import annotations

import os
import socket
import time
from typing import TYPE_CHECKING

import pytest

from apollo_dev.device import android_sdk, domain, emulator_adapter
from apollo_dev.stack import domain as stack_domain

if TYPE_CHECKING:
    import pathlib
    from collections.abc import Iterator

_FAKE_EMULATOR = """#!/bin/sh
echo "booting $2"
while true; do sleep 0.1; done
"""
_FAKE_AVDMANAGER = """#!/bin/sh
case "$1" in
  create) mkdir "$ANDROID_AVD_HOME/$4.avd" ;;
  delete) rm -r "$ANDROID_AVD_HOME/$4.avd" ;;
esac
"""


def _write_program(path: pathlib.Path, script: str) -> None:
    path.parent.mkdir(parents=True)
    path.write_text(script)
    path.chmod(0o755)


@pytest.fixture
def sdk(tmp_path: pathlib.Path) -> android_sdk.AndroidSdk:
    root = tmp_path / "sdk"
    for abi in ("arm64-v8a", "x86_64"):
        for image in ("android-31/google_apis", "android-37.0/google_apis_playstore"):
            (root / "system-images" / image / abi).mkdir(parents=True)
    located = android_sdk.AndroidSdk(
        root, tmp_path / "avd", tmp_path / "running", str(tmp_path)
    )
    _write_program(root / "emulator" / "emulator", _FAKE_EMULATOR)
    _write_program(root / "cmdline-tools/latest/bin/avdmanager", _FAKE_AVDMANAGER)
    return located


@pytest.fixture
def emulators(
    sdk: android_sdk.AndroidSdk,
) -> Iterator[emulator_adapter.LocalEmulators]:
    local = emulator_adapter.LocalEmulators(sdk)
    yield local
    for avd in ("apollo-one", "apollo-two"):
        local.remove(avd)


def _is_running(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return os.waitpid(pid, os.WNOHANG) == (0, 0)


class TestLocalEmulators:
    def test_should_find_a_started_emulator_again(
        self, emulators: emulator_adapter.LocalEmulators
    ) -> None:
        started = emulators.start("apollo-one", "31")

        assert emulators.find("apollo-one") == started
        assert emulators.start("apollo-one", "31") == started

    def test_should_give_each_emulator_its_own_ports(
        self, emulators: emulator_adapter.LocalEmulators
    ) -> None:
        one = emulators.start("apollo-one", "31")
        two = emulators.start("apollo-two", "31")

        assert one.console_port != two.console_port
        assert one.grpc_port != two.grpc_port

    def test_should_stop_and_delete_only_the_named_emulator(
        self,
        emulators: emulator_adapter.LocalEmulators,
        sdk: android_sdk.AndroidSdk,
    ) -> None:
        one = emulators.start("apollo-one", "31")
        two = emulators.start("apollo-two", "31")

        emulators.remove("apollo-one")

        assert not _is_running(one.pid)
        assert not (sdk.avd_home / "apollo-one.avd").exists()
        assert emulators.find("apollo-two") == two

    def test_should_ignore_an_emulator_that_has_stopped(
        self, emulators: emulator_adapter.LocalEmulators
    ) -> None:
        started = emulators.start("apollo-one", "31")
        os.kill(started.pid, 9)
        os.waitpid(started.pid, 0)

        assert emulators.find("apollo-one") is None

    def test_should_keep_the_emulator_log(
        self, emulators: emulator_adapter.LocalEmulators
    ) -> None:
        emulators.start("apollo-one", "31")
        deadline = time.monotonic() + 10
        while not emulators.recent_log("apollo-one") and time.monotonic() < deadline:
            time.sleep(0.05)

        assert emulators.recent_log("apollo-one") == "booting apollo-one"

    def test_should_remove_nothing_when_there_is_no_such_emulator(
        self, emulators: emulator_adapter.LocalEmulators
    ) -> None:
        emulators.remove("apollo-never-started")


class TestPickConsolePort:
    def test_should_skip_ports_that_are_claimed_or_in_use(self) -> None:
        first = emulator_adapter.pick_console_port(frozenset())
        second = emulator_adapter.pick_console_port(frozenset({first}))
        with socket.socket() as taken:
            taken.bind(("127.0.0.1", second + 1))

            third = emulator_adapter.pick_console_port(frozenset({first}))

        assert first < second < third


class TestAndroidSdk:
    @pytest.mark.parametrize(
        ("android", "image"),
        [
            ("31", "system-images;android-31;google_apis;"),
            ("37", "system-images;android-37.0;google_apis_playstore;"),
            ("37.0", "system-images;android-37.0;google_apis_playstore;"),
        ],
    )
    def test_should_pick_the_installed_image(
        self, sdk: android_sdk.AndroidSdk, android: str, image: str
    ) -> None:
        assert sdk.system_image(android).startswith(image)

    def test_should_list_installed_versions_when_one_is_missing(
        self, sdk: android_sdk.AndroidSdk
    ) -> None:
        with pytest.raises(
            stack_domain.InvalidArgumentError, match=r"Installed: 31, 37\.0"
        ):
            sdk.system_image("3")

    def test_should_prefer_the_configured_sdk(self, tmp_path: pathlib.Path) -> None:
        for folder in ("custom", "home/Library/Android/sdk"):
            (tmp_path / folder).mkdir(parents=True)

        located = android_sdk.locate(
            {"ANDROID_HOME": str(tmp_path / "custom")}, tmp_path / "home"
        )

        assert located.root == tmp_path / "custom"
        assert located.avd_home == tmp_path / "home/.android/avd"

    def test_should_say_when_there_is_no_sdk(self, tmp_path: pathlib.Path) -> None:
        with pytest.raises(domain.DeviceError, match="Set ANDROID_HOME"):
            android_sdk.locate({}, tmp_path)
