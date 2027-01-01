from __future__ import annotations

import os
import platform
from typing import TYPE_CHECKING

from apollo_dev import commands, output_files
from apollo_dev.device import adb_adapter, processes
from apollo_dev.device import domain as device_domain
from apollo_dev.pip import pictures_domain as domain

if TYPE_CHECKING:
    import pathlib

    from apollo_dev.device import android_sdk

_TEST_APK = "build/app/outputs/apk/androidTest/dev/debug/app-dev-debug-androidTest.apk"
_APP_APK = "build/app/outputs/apk/dev/debug/app-dev-debug.apk"
_ARTIST = (
    f"{adb_adapter.APP_PACKAGE}.test/io.jeph.apollo.assistant.orb.pictures.PipPictures"
)
_REMOTE_FOLDER = f"/sdcard/Android/data/{adb_adapter.APP_PACKAGE}/files/pip-pictures"
_BUILD_SECONDS = 1_800.0
_DRAW_SECONDS = 3_600.0


class EmulatorArtist:
    """Draws with the Kotlin of the checkout whose app is in the given folder."""

    def __init__(
        self,
        sdk: android_sdk.AndroidSdk,
        driver: adb_adapter.AdbDriver,
        app: pathlib.Path,
    ) -> None:
        self._sdk = sdk
        self._driver = driver
        self._app = app

    def draw(self, serial: str, output: pathlib.Path) -> None:
        if output.exists():
            msg = f"{str(output)!r} already exists. Choose a new folder."
            raise domain.PicturesError(msg)
        output_files.require_folder(output)
        self._build()
        for apk in (_APP_APK, _TEST_APK):
            self._driver.install(serial, self._app / apk, should_grant=False)
        self._driver.instrument(serial, _ARTIST, timeout_seconds=_DRAW_SECONDS)
        self._driver.pull(serial, _REMOTE_FOLDER, output)

    def _build(self) -> None:
        # Flutter creates the Gradle wrapper, but can't build the APK that draws.
        self._run(
            ["flutter", "build", "apk", "--config-only", "--debug", "--flavor", "dev"],
            self._app,
        )
        is_arm = platform.machine() in {"arm64", "aarch64"}
        target = "android-arm64" if is_arm else "android-x64"
        self._run(
            [
                "./gradlew",
                "--quiet",
                ":app:assembleDevDebug",
                ":app:assembleDevDebugAndroidTest",
                f"-Ptarget-platform={target}",
            ],
            self._app / "android",
        )

    def _run(self, argv: list[str], folder: pathlib.Path) -> None:
        java_home = self._sdk.java_home
        java = {} if java_home is None else {"JAVA_HOME": java_home}
        completed = processes.run(
            argv,
            timeout_seconds=_BUILD_SECONDS,
            env={**os.environ, "ANDROID_HOME": str(self._sdk.root), **java},
            cwd=folder,
        )
        if completed.returncode != 0:
            msg = f"{' '.join(argv)} failed: {commands.failure_text(completed)}"
            raise device_domain.DeviceError(msg)
