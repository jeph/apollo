from __future__ import annotations

import os
import pathlib
import plistlib
import shutil
from typing import TYPE_CHECKING

from apollo_dev import commands, output_files
from apollo_dev.pip import pictures_domain as domain

if TYPE_CHECKING:
    from apollo_dev.device import android_sdk

_ARTIST = pathlib.Path(__file__).parent / "mac_artist"
_RECORDER = "io.jeph.apollo.assistant.orb.pictures.PipRecorder"
_APP = "build/macos/Build/Products/Release/apollo.app/Contents/MacOS/apollo"
_BUILD_SECONDS = 1_800.0
_DRAW_SECONDS = 600.0


class MacArtist:
    """Draws on this Mac's own graphics chip, without opening a window.

    The shared Kotlin of the checkout records each frame, and a small Flutter app
    plays them with the checkout's shaders and its drawing player.
    """

    def __init__(self, sdk: android_sdk.AndroidSdk, app: pathlib.Path) -> None:
        self._sdk = sdk
        self._app = app
        self._project = app / "build/pip-artist"

    def draw(self, output: pathlib.Path) -> None:
        if output.exists():
            msg = f"{str(output)!r} already exists. Choose a new folder."
            raise domain.PicturesError(msg)
        output_files.require_folder(output)
        frames = self._project / "frames"
        self._create_project()
        self._record(frames)
        self._run(["flutter", "build", "macos", "--release"], self._project)
        (output / "shaders").mkdir(parents=True)
        self._run(
            [str(self._project / _APP), str(frames), str(output.resolve())],
            self._project,
            timeout_seconds=_DRAW_SECONDS,
        )
        shutil.copy(frames / "pictures.json", output)

    def _create_project(self) -> None:
        shutil.rmtree(self._project / "shaders", ignore_errors=True)
        shutil.rmtree(self._project / "lib", ignore_errors=True)
        self._run(
            [
                "flutter",
                "create",
                "--empty",
                "--platforms=macos",
                "--project-name=apollo",
                str(self._project),
            ],
            self._app,
        )
        shutil.copytree(self._app / "shaders/pip", self._project / "shaders")
        # Only what the drawing player needs of it is compiled.
        shutil.copytree(self._app / "lib", self._project / "lib", dirs_exist_ok=True)
        for source, folder in (
            (_ARTIST / "main.dart", "lib"),
            (_ARTIST / "AppDelegate.swift", "macos/Runner"),
            (_ARTIST / "MainMenu.xib", "macos/Runner/Base.lproj"),
        ):
            shutil.copy(source, self._project / folder)
        # The sandbox would keep it out of the folders with the frames and pictures.
        entitlements = self._project / "macos/Runner/Release.entitlements"
        entitlements.write_bytes(plistlib.dumps({}))
        info = self._project / "macos/Runner/Info.plist"
        info.write_bytes(
            plistlib.dumps(plistlib.loads(info.read_bytes()) | {"LSUIElement": True})
        )
        self._write_pubspec()

    def _write_pubspec(self) -> None:
        shaders = sorted((self._project / "shaders").glob("*.frag"))
        pubspec = (self._app / "pubspec.yaml").read_text().splitlines()
        sdk = next(line for line in pubspec if line.startswith("  sdk:"))
        widgets = next(line for line in pubspec if line.startswith("  material_ui:"))
        lines = [
            "name: apollo",
            "publish_to: none",
            "environment:",
            sdk,
            "dependencies:",
            "  flutter:",
            "    sdk: flutter",
            widgets,
            "flutter:",
            "  shaders:",
            *(f"    - shaders/{shader.name}" for shader in shaders),
        ]
        (self._project / "pubspec.yaml").write_text("\n".join(lines) + "\n")

    def _record(self, frames: pathlib.Path) -> None:
        # Flutter creates the Gradle wrapper.
        self._run(
            ["flutter", "build", "apk", "--config-only", "--debug", "--flavor", "dev"],
            self._app,
        )
        shutil.rmtree(frames, ignore_errors=True)
        self._run(
            [
                "./gradlew",
                "--quiet",
                ":app:testDevDebugUnitTest",
                "--rerun",
                "--tests",
                _RECORDER,
            ],
            self._app / "android",
            {"PIP_FRAMES": str(frames)},
        )

    def _run(
        self,
        argv: list[str],
        folder: pathlib.Path,
        more_env: dict[str, str] | None = None,
        *,
        timeout_seconds: float = _BUILD_SECONDS,
    ) -> None:
        java_home = self._sdk.java_home
        java = {} if java_home is None else {"JAVA_HOME": java_home}
        try:
            completed = commands.run(
                argv,
                timeout_seconds=timeout_seconds,
                env={
                    **os.environ,
                    "ANDROID_HOME": str(self._sdk.root),
                    **java,
                    **(more_env or {}),
                },
                cwd=folder,
            )
        except commands.CommandError as error:
            raise domain.ArtistError(str(error)) from error
        if completed.returncode != 0:
            msg = f"{' '.join(argv)} failed: {commands.failure_text(completed)}"
            raise domain.ArtistError(msg)
